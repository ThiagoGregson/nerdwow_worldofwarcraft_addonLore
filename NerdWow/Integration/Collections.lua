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

-- 0.54.0: tamanho pelo texto (desenho 59 × 38 do mockup vezes a unidade do corpo), limitado à área livre; sem a escala
-- tipográfica, o tamanho proporcional à tela de antes.
UI.DESIGN = { width = 902.69 * 59 / 38, height = 902.69, minWidth = 1000, minHeight = 460 }
local function area(w, h)
    local result = addon.AccountItemsUI.Area(w, h)
    result.right = w * .975
    return result
end
UI.Area = area
function UI.Bounds(width, height, t)
    local unit = math.min(width, height * 3440 / 1440) / 100
    local cardUnit = math.max(unit, 17)
    local w, h
    if t and t.winRow then
        w, h = Kit.AccountSize(t, UI.DESIGN, addon.AccountItemsUI.Room(width, height, area, 4))
    else
        w = math.min(59 * cardUnit + 1.24 * unit, width * .9)
        h = math.min(38 * cardUnit + 1.24 * unit, 42 * unit, height * .76)
    end
    return { left = width - w - unit * 4, top = height - h - unit * 7, width = w, height = h }
end

-- 0.55.0: redimensionável; mínimo usável = 80% da largura e 60% da altura padrão (abaixo da composição, a página rola).
addon.Pieces.Register({ id = PIECE, title = TITLE, chapter = "bag", anchor = "BOTTOMRIGHT",
    bounds = UI.Bounds, area = area, resizable = true, minSize = addon.Pieces.Least(UI.Bounds, .8, .6) })


local build,object,fit,label,panel,button,paintFocus=addon.Window.AccountControls(UI,st,ui,safe,speak,PIECE)
-- 0.55.0: quantas abas, filtros e ordens existem (estado lembrado: valor fora disso é ignorado).
UI.STATE={tab=3,mode=4,sort=function() return st.tab==3 and #achSort or #sorts end}

function UI.Geometry(w,h,font,k)
    return Kit.AccountGeometry(w,h,k or font/12.6)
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
    local y=g.height-g.row*.68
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
function UI.UpdateProgress()
    if ui.root and ui.root:IsShown() then safe(progress) end
end

local parts=Kit.AccountComponents(st,ui,button,fit,label,panel)
local expansions={classic="Clássico",tbc="The Burning Crusade",wotlk="Wrath of the Lich King",cata="Cataclysm",mop="Mists of Pandaria"}
local shortExp={classic="Clássico",tbc="TBC",wotlk="WotLK",cata="Cata",mop="MoP"}
local function categoryTitle(value)
    return (value:gsub("^%l",string.upper))
end

local function track(m,c)
    if not c then return end
    if m.achievement then A.Track(m,c) else M.Track(c.mounts,m.id) end
    UI.Refresh(true)
end
local function tracked(m,c)
    if not c then return false end
    if m.achievement then return A.Tracked(m,c) end
    local t=c.mounts.tracks and c.mounts.tracks[m.id]
    return t and t.active
end
local function activeCharacter()
    local me=not st.fixture and addon.AccountInventoryAPI.Me()
    for _,c in ipairs(st.chars) do if me and c.guid==me.guid then return c end end
    return st.chars[1]
end
local function copyLink(m)
    local link=m.achievement and ("https://www.wowhead.com/pt/achievement="..m.achievement) or
        m.item and ("https://www.wowhead.com/pt/item="..m.item) or m.spell and ("https://www.wowhead.com/pt/spell="..m.spell)
    Kit.copyLink(link)
end

local function weekly(m,reset)
    local available,attempts,miss,known=0,0,1,true
    for _,person in ipairs(st.chars) do
        local record=person.mounts.tracks and person.mounts.tracks[m.id]
        attempts=attempts+(record and record.attempts or 0)
        local state,_,route=M.Status(m,person,st.now)
        if state=="Livre" then
            available=available+1
            local rate=M.Chance(route)
            if rate then miss=miss*(1-rate/100) else known=false end
        end
    end
    local odds=available>0 and known and (" · %.2f%% na semana"):format((1-miss)*100) or ""
    return "Reinício "..reset.." · "..available.." podem tentar"..odds.." · "..attempts.." tentativas na conta"
end

local function render()
    if not st.geometry or not ui.root:IsShown() or combat() then return end
    ui.used,st.controls={},{}
    parts.begin()
    local g=st.geometry
    local total=g.height
    local r,p,w=g.row,g.pad,g.w
    ui.win.accountFlowMargin=p
    local h=g.action
    local left=w*.46
    st.listRight=p+left
    local x,width=left+2*p,w-left-p
    local y,bottom=g.listY,total-r*.80
    local inner,content=x+p,width-2*p
    local fixture=st.fixture
    local totals=st.tabTotals or {}
    local count=fixture and (fixture.mountCount or #fixture.rows) or totals[1] or 0
    local reset=fixture and fixture.resetText or st.week and date("%d/%m %H:%M",st.week) or "não informado"
    local trackCount=st.trackCount or 0
    ui.win.AccountHeading(count.." montarias · "..#st.chars.." personagens rastreados · reinício semanal: "..reset,trackCount)
    parts.tabs({{title="Montarias",count=fixture and #fixture.rows or count,action=function() UI.SetTab(1) end},
        {title="Transmog",count=fixture and #fixture.tmog or totals[2] or (#(J.List())+#J.questKeys),action=function() UI.SetTab(2) end},
        {title="Conquistas",count=fixture and #fixture.ach or totals[3] or #A.rows,action=function() UI.SetTab(3) end}},p,0,w,g.tab,st.tab,read("reduceMotion")~=true)
    local orders=st.tab==3 and achSort or sorts
    parts.search(p,g.searchY,w,g.search,st.tab==3 and "Buscar… @nome  cat:  -palavra  /" or "Buscar… @nome  fonte:  exp:  chance<2  /",fixture and fixture.visual and st.tab~=3 and st.sort==1 and "Faltando primeiro" or orders[st.sort],function()
        st.sort=st.sort%#orders+1; UI.Refresh()
    end,function() st.help=not st.help; render() end)
    local chipX=p
    for i,title in ipairs(chips) do
        if st.tab==3 and i==3 then title="Concluídas" end
        local mode=i
        chipX=chipX+parts.chip(title,st.counts and st.counts[i] or 0,chipX,g.chipY,w/4-r*.15,g.chip,function()
            st.mode=mode; UI.Refresh()
        end,i==st.mode,nil,i==4 and "icon_i_nd_star" or nil)
    end
    label(#st.rows.." resultados",p+w*.85,g.resultY,w*.15,"winRowNote",st.theme.inkSoft)
    parts.panel(x,y,width,bottom-y)
    local rowH=st.tab==3 and g.progressRowHeight or g.rowHeight
    st.visible=math.max(1,math.floor((bottom-y+g.rowGap)/(rowH+g.rowGap)))
    for i=1,st.visible do
        local n=st.offset+i
        local m=st.rows[n]
        if m then
            local d=m.drop
            local exp=m.exp or d and d.exp
            local rate=M.Chance(d)
            local subtitle=m.achievement and (m.category.." · "..(m.owned and "Concluída" or math.floor(m.fraction*100).."%")) or
                (categoryTitle(m.source)..(d and d.name and " · "..d.name or "")..(exp and " · "..(shortExp[exp] or exp) or ""))
            local value=m.achievement and tostring(m.points).." pts" or m.owned and "Coletada" or rate and tostring(rate).."%" or nil
            parts.row({title=m.name,subtitle=subtitle,project=m.project,icon=m.icon or "icon_i_ck_horse",value=value,valueColor=m.owned and "9ff5b8" or nil,
                color=m.achievement and "ffd100" or addon.ItemQuality.Color(m.quality,"a335ee"),dim=not m.owned,
                fraction=m.fraction or (m.owned and 1 or 0),tracked=m.tracked,selected=n==st.selected,
                select=function() st.selected,st.page,st.help=n,0,false; render() end,
                track=function() track(m,activeCharacter()) end},p,y+(i-1)*(rowH+g.rowGap),left,rowH)
        end
    end
    local m=st.rows[st.selected]
    local function line(value,top) label(value,inner,top,content,"winRowNote",st.theme.inkSoft) end
    if st.help then
        local tips=st.tab==3 and {"@nome · falta para o personagem","cat:montarias · categoria","-palavra · excluir","Tab · completar sugestão","Setas · navegar","Enter · ativar"} or
            {"@nome · livre nesta semana","fonte:chefe · vendedor · missão","exp:tbc · expansão conhecida","chance<2 · só com fonte registrada","-palavra · excluir","tipo:arma · tipo:armadura"}
        for i,v in ipairs(tips) do line(v,y+(i-.85)*r) end
    elseif ui.search:HasFocus() and #st.suggestions>0 then
        for i=1,math.min(st.visible,#st.suggestions) do
            local token=st.suggestions[i]
            parts.action(token,inner,y+(i-1)*r,content,h,function() UI.Accept(token) end,i==st.suggestion)
        end
    elseif m then
        local color=m.achievement and "ffd100" or addon.ItemQuality.Color(m.quality,"a335ee")
        local top=y+p*.35
        local subtitle,status
        if m.achievement then
            subtitle=m.category.." · "..(m.account and "progresso ligado à conta" or "por personagem")
            status=m.owned and "Concluída" or "Em andamento · "..math.floor(m.fraction*100).."%"
        else
            subtitle=m.kindLabel or m.kind or (m.usable and "Montaria · utilizável" or "Montaria")
            status=m.owned and "Coletada" or "Não coletada"
        end
        local detail=parts.detail(m.name,subtitle,status,m.icon or "icon_i_ck_horse",color,inner,top,content,r*1.6,function() speak(m.name.." · "..status) end)
        detail.itemLink=not fixture and m.link or nil
        top=parts.flow(top,detail.detailHeight)+g.rowGap
        if m.description and m.description~="" then
            detail.description=detail.description.."\n"..m.description
            local used=parts.quote(m.description,inner,top,content,r*1.3,m.achievement and "winRowNote" or "winSubtitle",m.achievement and st.theme.ink or "ffd100")
            top=parts.flow(top,used)+g.rowGap
        end
        local actionY=bottom-r*.87
        local c=st.chars[1+(st.who or 0)%math.max(1,#st.chars)]
        if m.achievement then
            line(math.floor(m.fraction*100).."% · "..m.points.." pontos",top)
            Kit.meter(detail,r,r*1.56,content-r,r*.06,m.fraction,"ffd100")
            top=parts.flow(top,r*.90)
            if c then
                label(m.account and "PROGRESSO COMPARTILHADO NA CONTA" or "PROGRESSO DE CADA PERSONAGEM",inner,top,content,"winGroup",st.theme.inkSoft)
                top=parts.flow(top,r*.78)
                local step=g.person+g.rowGap
                local count=math.min(#st.chars,math.max(2,math.floor((actionY-top-r*3.5)/step)*2))
                local start=math.floor((st.who or 0)/count)*count
                local cellW=(content-p*.35)/2
                for i=1,count do
                    local person=st.chars[start+i]
                    if person then
                        local index=start+i-1
                        local progress=A.Progress(m,person)
                        local pct=math.floor(A.Fraction(m.criteria,progress)*100)
                        parts.person(person.name,progress and tostring(pct).."% dos critérios" or "Sem leitura",pct==100 and "Concluída" or "",Kit.classColor(person.class),
                            inner+((i-1)%2)*(cellW+p*.35),top+math.floor((i-1)/2)*step,cellW,g.person,
                            function() st.who=index; st.page=0; render() end,person==c,Kit.classIcon(person.class))
                    end
                end
                if #st.chars>count then parts.action("Mais ›",inner+content*.75,top-r*.75,content*.25,r*.40,function() st.who=(start+count)%#st.chars; st.page=0; render() end) end
                top=parts.flow(top,math.ceil(count/2)*step-g.rowGap)+g.rowGap
            end
            local tab,id=A.Target(m)
            local reward=m.reward~="" and m.reward or m.rewardKind or "Sem recompensa"
            parts.pair("Recompensa",reward,inner,top,content,r*.70,tab and function() UI.SetTab(tab,id) end)
            top=parts.flow(top,r*.70)+g.rowGap
            label("CRITÉRIOS",inner,top,content,"winGroup",st.theme.inkSoft)
            top=parts.flow(top,r*.78)
            local step=g.objective+g.rowGap
            local per=math.max(1,math.floor((actionY-top)/step))
            local pages=math.max(1,math.ceil(#m.criteria/per)); st.page=st.page%pages
            local row=c and A.Progress(m,c)
            for i=1,per do
                local index=st.page*per+i
                local criterion=m.criteria[index]
                if criterion then
                    local v=row and row.values[index]
                    local done=row and (row.done or v==1)
                    local have=done and criterion.need or v and v-1 or 0
                    parts.objective(criterion.name,have.." / "..criterion.need,done,have/criterion.need,inner,top+(i-1)*step,content,g.objective,function() speak(criterion.name) end)
                end
            end
            if pages>1 then parts.action("Critérios "..(st.page+1).."/"..pages.." ›",inner+content*.60,top-r*.48,content*.40,r*.43,function() st.page=(st.page+1)%pages; render() end) end
            local visible=math.min(per,#m.criteria-st.page*per)
            if visible>0 then top=parts.flow(top,visible*step-g.rowGap)+g.rowGap end
        else
            local d=m.drop
            local exp=m.exp or d and d.exp
            local source=d and table.concat({d.name or "",d.place or ""}," · "):gsub("^ · ",""):gsub(" · $","") or m.sourceText or ""
            parts.source(categoryTitle(m.source),source,inner,top,content,r*.78,function() UI.Query("fonte:"..m.source) end)
            top=parts.flow(top,r*.78)+g.rowGap
            local rate=M.Chance(d)
            if rate then parts.pair("Chance",rate.."% · "..d.reference,inner,top,content,r*.78); top=parts.flow(top,r*.78)+g.rowGap end
            if exp then
                parts.pair("Expansão",expansions[exp] or exp,inner,top,content,r*.78,function() UI.Query("exp:"..exp) end)
                top=parts.flow(top,r*.78)+g.rowGap
            end
            if m.kind and d and d.encounter then
                parts.action("Mostrar no Diário de Aventuras",inner,top,content,r*.68,function() if not fixture then J.Open(m); UI.Toggle(false) end end)
                top=parts.flow(top,r*.68)+g.rowGap
            end
            if d then
                local used=parts.quote(weekly(m,reset),inner,top,content,r*1.75,"winRowNote",st.theme.inkSoft)
                top=parts.flow(top,used)+g.rowGap
            end
            label("RASTREIO NA CONTA",inner,top,content,"winGroup",st.theme.inkSoft)
            top=parts.flow(top,r*.75)
            local personH=g.person
            local per=math.max(2,math.floor((actionY-top)/(personH+r*.08))*2)
            local pages=math.max(1,math.ceil(#st.chars/per)); st.page=st.page%pages
            local cellW=(content-p*.35)/2
            for i=1,per do
                local person=st.chars[st.page*per+i]
                if person then
                    local t=person.mounts.tracks and person.mounts.tracks[m.id]
                    local state=M.Status(m,person,st.now)
                    local note=d and ((t and t.attempts or 0).." tentativas") or (person.class or "")
                    parts.person(person.name,note,state or (tracked(m,person) and "Rastreando" or "Rastrear"),Kit.classColor(person.class),
                        inner+((i-1)%2)*(cellW+p*.35),top+math.floor((i-1)/2)*(personH+r*.08),cellW,personH,
                        function() track(m,person) end,tracked(m,person),Kit.classIcon(person.class))
                end
            end
            if pages>1 then parts.action("Mais "..(st.page+1).."/"..pages.." ›",inner+content*.65,top-r*.45,content*.35,r*.43,function() st.page=(st.page+1)%pages; render() end) end
            local visible=math.min(per,#st.chars-st.page*per)
            if visible>0 then top=parts.flow(top,math.ceil(visible/2)*(personH+r*.08)-r*.08)+g.rowGap end
        end
        local actions={{tracked(m,c) and "Rastreando" or "Rastrear",c and function() track(m,c) end,"icon_i_nd_star"},
            {m.achievement and "Abrir no jogo" or "Criar projeto",m.achievement and function() if not fixture then A.Open(m.achievement); UI.Toggle(false) end end},
            {"Copiar link",(m.achievement or m.item or m.spell) and function() copyLink(m) end,"icon_i_ch_copy"},{"QR code",nil}}
        for i,a in ipairs(actions) do
            parts.action(a[1],inner+(i-1)*content/4,top,content/4-r*.12,h,a[2],i==1 and tracked(m,c),a[3],i==2 and not m.achievement)
        end
        parts.flow(top,h)
    else
        parts.empty(st.busy and "Consultando diário…" or "Nenhum resultado",p,y+p,left,"rows")
        local center=(y+bottom)/2-r*.8
        parts.empty("Nenhum resultado para mostrar.",inner,center,content,"details",true)
        if not st.busy and (st.query~="" or st.personFilter or st.mode~=1) then
            parts.action("Limpar busca",inner+content*.30,center+r*.8,content*.40,h,function()
                st.personFilter,st.mode,st.help=nil,1,false
                ui.search:ClearFocus(); UI.Query("")
            end)
        end
    end
    ui.progress=nil
    if st.tab~=3 and not fixture and J and J.progress and not st.error and (J.scanning or st.query=="") then
        ui.progress,ui.progressText=object("label"),nil
        Kit.anchor(ui.progress,ui.win.body,p,bottom+r*.05)
        ui.fill,ui.spark=object("bar"),object("bar")
        for _,tex in ipairs({ui.fill,ui.spark}) do tex:SetColorTexture(1,1,1,1); tex:Show() end
        Kit.tint(ui.fill,st.theme.fx2 or st.theme.glow,.75); Kit.tint(ui.spark,st.theme.ink,.95)
        progress()
    else label(st.error or (st.busy and "Buscando…" or #st.rows.." resultados · Setas selecionar · / buscar"),p,bottom+r*.05,w,"winStatNote") end
    for kind,list in pairs(ui.objects) do
        for i=(ui.used[kind] or 0)+1,#list do
            if kind=="panel" then list[i].SetShown(false) else list[i]:Hide() end
        end
    end
    paintFocus(false)
end

local function sortKey(m)
    if m.achievement then return A.SortKey(m,st.sort) end
    if st.sort==1 and st.fixture and st.fixture.visual then return m.owned and 1 or 0 end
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
    st.tabTotals=st.tabTotals or {}
    if not st.target then st.tabTotals[st.tab]=total end
    local trackedIDs={}
    for _,c in ipairs(st.chars) do
        for id,t in pairs(c.mounts.tracks or {}) do if t.active then trackedIDs[id]=true end end
    end
    local trackCount=0
    for _ in pairs(trackedIDs) do trackCount=trackCount+1 end
    if fixture then
        for _,m in ipairs(fixture.ach or {}) do
            for _,c in ipairs(st.chars) do if A.Tracked(m,c) then trackCount=trackCount+1; break end end
        end
    else trackCount=trackCount+A.TrackingCount(st.chars) end
    st.trackCount=trackCount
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
            elseif debugprofilestop()-start>=3 then addon.Performance.Timer("Collections.After",C_Timer.After,0,function() safe(step) end); return end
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
            if (start and debugprofilestop()-start>=3) or (not start and not fixture and index%60==0) then addon.Performance.Timer("Collections.After2",C_Timer.After,0,function() safe(step) end); return end
        end
        if #rows>1 then
            sorted=sorted or coroutine.create(sortRows)
            while true do
                local ok,value=coroutine.resume(sorted,rows)
                if not ok then error(value) end
                if value then rows=value; break end
                if start and debugprofilestop()-start>=3 then addon.Performance.Timer("Collections.After3",C_Timer.After,0,function() safe(step) end); return end
            end
        end
        st.rows,st.counts,st.busy=rows,counts,false
        st.selected=keep and math.max(1,math.min(st.selected,#rows)) or 1
        st.offset=keep and math.min(st.offset,st.selected-1) or 0
        render()
    end
    if not fixture and C_Timer then addon.Performance.Timer("Collections.After4",C_Timer.After,0,function() safe(step) end) else step() end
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
    st.tab,st.mode,st.page,st.selected,st.offset=tab,tab==2 and not target and not (st.fixture and st.fixture.visual) and 2 or 1,0,1,0
    st.rows,st.counts={},nil
    if tab==3 and not st.fixture and A.RequestProgress then A.RequestProgress() end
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
            for _=1,#st.controls do
                st.focus=(st.focus-1+(back and -1 or 1))%#st.controls+1
                if not st.controls[st.focus].accountDisabled then break end
            end
            paintFocus(true)
        elseif key=="ENTER" or key=="SPACE" then local b=st.controls[st.focus]; if b and not b.accountDisabled then b.action() end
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
        local subtitle=PIECE=="qlog" and "000 missões nos registros de 00 personagens · 00 conquistas de missão ligadas" or "0000 montarias · 00 personagens rastreados · reinício semanal: terça, 00/00, 00:00 (Brasília)"
        -- 0.54.0: altura mínima do corpo (px do mockup) que a composição pede; menor que isso, a página rola.
        local layout = ui.win.Render({ layout = L, theme = st.theme, sizes = sizes, accountTextSize=size, title = TITLE,subtitle = subtitle,
            minBody = PIECE=="qlog" and 600 or 580 })
        st.typeset=layout.typesetter
        ui.win.SetMotion(false, false)
        st.geometry = UI.Geometry(layout.innerWidth, layout.bodyHeight, sizes.winRow,layout.accountScale)
        st.cache={}
        ui.search:SetScript("OnTextChanged",function(self,user)
            if user and not combat() then st.target=nil; st.query=self:GetText(); if st.query:find("@",1,true) then st.personFilter=nil end; UI.Refresh() end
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
            -- 0.55.0: guarda o estado ao fechar (também pelo Esc) e relê o do perfil na primeira abertura.
            if not st.keepHooked then
                st.keepHooked=true
                ui.root:HookScript("OnHide",addon.Performance.Wrap("Collections.OnHide",function() addon.Window.Save(PIECE) end))
                addon.Window.TrackScroll(ui.win.frame,"lista",function() return st.offset end,function(offset)
                    st.offset=offset
                    if ui.root:IsShown() and not combat() then render() end
                end,function()
                    local offset,stash=st.offset,st.stash
                    return function() st.offset,st.stash=offset,stash end
                end)
            end
            if addon.Window.Recall(PIECE) then ui.search:SetText(st.query or "") end
            st.keyboard, st.focus = false, st.tab
            ui.root:Show()
            ui.win.Show()
            if PIECE=="mounts" and st.tab==3 and not st.fixture and A.RequestProgress then A.RequestProgress() end
            ui.root:EnableKeyboard(true)
            ui.root:SetPropagateKeyboardInput(true)
            if not safe(UI.Layout) then
                addon.FontAPI.Watch(function()
                    addon.FontAPI.Watch(nil, PIECE)
                    safe(UI.Layout)
                end, PIECE)
            end
        elseif ui.root then
            st.generation=st.generation+1
            st.cache={}
            ui.root:Hide()
            ui.win.Hide()
        end
        return true
    end

    function UI.Initialize(settings, options)
        -- 0.59.0: a janela é escolhida pela peça (Missões também tem abas desde as Histórias).
        local collections=PIECE=="mounts"
        if collections and A then
            function A.ViewActive() return st.tab==3 and not st.fixture and ui.root and ui.root:IsShown() end
            A.changed=function() if A.ViewActive() then safe(UI.Refresh,true) end end
        end
        st.settings, st.pieces = settings, options.Pieces
        -- 0.55.0 (Roadmap 3.12): aba, filtro, ordem, busca, item selecionado e rolagem, por perfil. Número fora do que a
        -- janela tem (UI.STATE) é ignorado; selecionado e deslocamento passam pelo limite do Refresh(true).
        local function whole(value,most)
            local n=type(most)=="function" and most() or most
            return type(value)=="number" and value==math.floor(value) and value>=1 and value<=(n or 0)
        end
        addon.Window.Keep(PIECE,{settings=settings,shown=function() return ui.root~=nil and ui.root:IsShown() end,
            save=function()
                local out={tab=UI.SetTab and st.tab or nil,mode=st.mode,sort=st.sort,query=st.query~="" and st.query or nil,
                    selected=(st.selected or 1)>1 and st.selected or nil,offset=(st.offset or 0)>0 and st.offset or nil}
                -- Estado próprio da janela (Missões: filtros, busca e seleção de cada aba).
                if UI.SaveExtra then for key,value in pairs(UI.SaveExtra()) do out[key]=value end end
                return out
            end,
            load=function(map)
                local limits=UI.STATE or {}
                if UI.SetTab and whole(map.tab,limits.tab) then st.tab=map.tab; st.cache={}; st.rows,st.counts={},nil end
                if whole(map.mode,limits.mode) then st.mode=map.mode end
                if whole(map.sort,limits.sort) then st.sort=map.sort end
                if type(map.query)=="string" then st.query=map.query:sub(1,64) end
                if whole(map.selected,1e6) then st.selected=map.selected end
                if type(map.offset)=="number" and map.offset>=0 then st.offset=math.floor(map.offset) end
                if UI.LoadExtra then UI.LoadExtra(map) end
            end})

        settings.Subscribe(function(keys)
            for _, key in ipairs(keys) do
                if key == "theme" or key == "themeAuto" or key == "textSize" or key == "interfaceScale" or key == "pieceAlpha"
                    or key == "pieces" or key == "profile" or key == "reduceMotion" or key == "fairyDust" then
                    safe(UI.Layout)
                    return
                end
            end
        end)
        if not rawget(_G, "CreateFrame") or not rawget(_G, collections and "C_MountJournal" or "C_QuestLog") then return end
        if not collections and not C_QuestLog.GetNumQuestLogEntries then return end
        local events = CreateFrame("Frame")
        for _, name in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do
            events:RegisterEvent(name)
        end
        events:SetScript("OnEvent", addon.Performance.Wrap("Collections.OnEvent",function(_, name)
            if not ui.root or not ui.root:IsShown() then return end
            if name == "PLAYER_REGEN_DISABLED" then ui.root:EnableKeyboard(false)
            else
                if name == "PLAYER_REGEN_ENABLED" then
                    ui.root:EnableKeyboard(true)
                    ui.root:SetPropagateKeyboardInput(true)
                end
                safe(UI.Layout)
            end
        end))
    end


    function UI.UseFixture(data)
        st.cache={}
        st.tab,st.target,st.who=1,nil,0
        st.fixture=data
        st.personFilter=data and data.defaultWho or nil
        st.trackCount,st.tabTotals=nil,nil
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
        tab=st.tab,geometry=st.geometry,rows=st.rows,selected=st.selected,controls=st.controls,regions=addon.Window.AccountRegions(ui.win)}
end
BINDING_NAME_NERDWOW_COLLECTIONS=TITLE
function NerdWow_ToggleCollections() return UI.Toggle() end
