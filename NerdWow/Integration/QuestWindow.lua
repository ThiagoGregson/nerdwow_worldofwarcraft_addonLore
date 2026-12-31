local _,addon=...
local UI={ROOT="NerdWowQuestRegister"}
addon.QuestWindow=UI
local Q,Kit=addon.QuestRegister,addon.Window.Kit
local TITLE,PIECE="Missões","qlog"
local st={tab=1,selected=1,focus=1,query="",offset=0,mode=1,sort=1,page=0,rows={},chars={},generation=0}
local ui={}
local function combat() return InCombatLockdown and InCombatLockdown() == true end
local function read(key) return st.settings.Read(key) end
local function speak(value) addon.Window.SpeakFocus(read("orgSpeak"), value) end
local function safe(fn, ...)
    local ok, fault = addon.DiagnosticAPI.Try(fn, ...)
    if not ok then addon.DiagnosticAPI.Record("interface", "qlog_window_failed", fault, { stage = "qlog" }) end
    return ok
end

UI.Bounds=addon.CollectionsUI.Bounds
UI.Geometry=addon.CollectionsUI.Geometry
-- 0.55.0: redimensionável; mínimo usável = 80% da largura e 60% da altura padrão (abaixo da composição, a página rola).
addon.Pieces.Register({ id = PIECE, title = TITLE, chapter = "bag", anchor = "BOTTOMRIGHT",
    bounds = UI.Bounds, area = addon.CollectionsUI.Area, window = true, resizable = true, minSize = addon.Pieces.Least(UI.Bounds, .8, .6) })


local build,object,fit,label,panel,button,paintFocus=addon.Window.AccountControls(UI,st,ui,safe,speak,PIECE)
-- 0.55.0: filtros (Todas, Prontas, Rastreadas, Com conquista, Com projeto) e ordens (zona, nome) do estado lembrado.
UI.STATE={tab=3,mode=5,sort=2}


-- 12.1.7: GetCoinTextureString não existe como global (35 falhas qlog_window_failed na 0.45.0 e na 0.46.0, que
-- interrompiam o render antes de pintar as linhas). Usa a de C_CurrencyInfo, se houver; senão, texto simples.
local function coins(copper)
    local api=C_CurrencyInfo
    if type(api)=="table" and type(api.GetCoinTextureString)=="function" then return api.GetCoinTextureString(copper) end
    local parts={}
    local gold,silver,rest=math.floor(copper/10000),math.floor(copper/100)%100,copper%100
    if gold>0 then parts[#parts+1]=gold.." ouro" end
    if silver>0 then parts[#parts+1]=silver.." prata" end
    if rest>0 or #parts==0 then parts[#parts+1]=rest.." cobre" end
    return table.concat(parts," ")
end

local function rewards(v)
    if v.reward then return v.reward end
    local list={}
    if (v.money or 0)>0 then list[#list+1]=coins(v.money) end
    if (v.xp or 0)>0 then list[#list+1]=v.xp.." EXP" end
    for _,r in ipairs(v.rewards or {}) do
        local name=Q.RewardName(r)
        list[#list+1]=(r.choice and "Escolha · " or "")..(name or "Carregando…").." × "..r.count
    end
    if #list>0 then return table.concat(list," · ") end
end

local function summary(v)
    if v.ready then return "Pronta para entregar" end
    if v.complete then return "Concluída" end
    local done=0
    for _,o in ipairs(v.objectives) do if o.done then done=done+1 end end
    return #v.objectives>0 and (done.."/"..#v.objectives.." objetivos") or "Em andamento"
end

local function fraction(v)
    if v.ready or v.complete then return 1 end
    local f=0
    for _,o in ipairs(v.objectives) do f=f+(o.done and 1 or math.min(1,o.have/math.max(1,o.total))) end
    return f/math.max(1,#v.objectives)
end
local function watch(v)
    if not v.current then speak("Rastreio no personagem ativo"); return end
    if st.fixture then v.tracked=not v.tracked; UI.Refresh(true)
    elseif Q.Watch(v.id) then speak("Rastreio atualizado") else speak("Rastreio indisponível") end
end

local parts=Kit.AccountComponents(st,ui,button,fit,label,panel)
local EMPTY_STATS={all=0,ready=0,tracked=0,ach=0,project=0,names={},people={},classes={},achievements=0}

local render
-- Aba Registro (0.45.0): lista agrupada por zona e o painel da missão escolhida.
local function renderLog()
    local g=st.geometry
    local total=g.height
    local r,p,w=g.row,g.pad,g.w
    ui.win.accountFlowMargin=p
    local h=g.action
    local y,bottom=g.questListY,total-r*.80
    local left=w*.46
    st.listRight=p+left
    local x,width=left+2*p,w-left-p
    local stats=st.stats or EMPTY_STATS
    parts.search(p,g.searchY,w,g.search,"Buscar…  @nome  zona:  tipo:  /",st.sort==1 and "Por zona" or "Por nome",function()
        st.sort=3-st.sort; UI.Refresh()
    end,function() st.help=not st.help; render() end)
    local names=stats.names
    local pages=math.max(1,math.ceil(#names/6))
    st.people=(st.people or 0)%pages
    local function person(name)
        st.personFilter=name
        UI.Refresh()
    end
    local chipX=p
    local slots=math.min(6,#names)+1+(pages>1 and 1 or 0)
    local maxChip=w/slots-r*.13
    chipX=chipX+parts.chip("Todos",stats.all,chipX,g.chipY,maxChip,g.personChip,function() person() end,not st.personFilter)
    for i=1,math.min(6,#names) do
        local name=names[st.people*6+i]
        if name then
            chipX=chipX+parts.chip(name,stats.people[name],chipX,g.chipY,maxChip,g.personChip,function() person(name) end,
                st.personFilter==name,Kit.classColor(stats.classes[name]) or stats.colors[name],Kit.classIcon(stats.classes[name]))
        end
    end
    if pages>1 then parts.chip("Mais ›",nil,chipX,g.chipY,maxChip,g.personChip,function() st.people=st.people+1; render() end) end
    chipX=p
    local counts=stats.status or {stats.all,stats.tracked,stats.ready,stats.ach,stats.project}
    local filters={{"Todas",counts[1],1},{"Rastreadas",counts[2],3},{"Prontas",counts[3],2},{"Com conquista",counts[4],4},{"Com projeto",counts[5],5}}
    for _,entry in ipairs(filters) do
        local mode=entry[3]
        chipX=chipX+parts.chip(entry[1],entry[2],chipX,g.questChipY,w/5-r*.13,g.chip,function() st.mode=mode; UI.Refresh() end,st.mode==mode,nil,mode==3 and "icon_i_nd_star" or nil)
    end
    label(#st.rows.." missões",p+w*.85,g.questResultY,w*.15,"winRowNote",st.theme.inkSoft)
    parts.panel(x,y,width,bottom-y)
    local groups={}
    for _,row in ipairs(st.rows) do local area=row.holders[1].area; groups[area]=(groups[area] or 0)+1 end
    local last,top=nil,y
    st.visible=0
    ui.win.questStar=nil
    local rowH=g.progressRowHeight
    for n=st.offset+1,#st.rows do
        local row=st.rows[n]
        local v=row.holders[1]
        local group=st.sort==1 and v.area~=last
        if top+rowH+(group and g.group+g.rowGap or 0)>bottom then break end
        if group then
            parts.group(v.area,groups[v.area],v.zoneIcon or "icon_i_mmap",p,top,left,g.group)
            last=v.area; top=top+g.group+g.rowGap
        end
        local info=v.name..(#row.holders>1 and " +"..(#row.holders-1) or "").." · "..(v.chapter or v.type)
        local b,star=parts.row({title=row.title,subtitle=info,icon=v.ready and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\AvailableQuestIcon",
            color="ffd100",value=v.ready and "Pronta" or math.floor(fraction(v)*100).."%",valueColor=v.ready and "9ff5b8" or nil,
            fraction=fraction(v),selected=n==st.selected,tracked=v.tracked,select=function()
                st.selected,st.page,st.linkPage,st.accountPage,st.help=n,0,0,0,false
                st.detailHolder=nil
                render()
            end,
            track=function() watch(v) end},p,top,left,rowH)
        ui.win.questStar=star.icon
        st.visible=st.visible+1
        top=top+rowH+g.rowGap
    end
    local row=st.rows[st.selected]
    local inner=x+p; local content=width-p*2
    if st.help then
        for i,v in ipairs({"@nome · personagem","zona:vale ou z:vale","tipo:campanha ou t:campanha","-palavra · excluir","prontas · para entregar","Tab · completar sugestão"}) do
            label(v,inner,y+r*(i-.85),content,"winRowNote")
        end
    elseif ui.search:HasFocus() and #st.suggestions>0 then
        for i=1,math.min(math.floor((bottom-y)/r),#st.suggestions) do
            local token=st.suggestions[i]
            parts.action(token,inner,y+(i-1)*r,content,h,function() UI.Accept(token) end,i==st.suggestion)
        end
    elseif row then
        local v=st.detailHolder or row.holders[1]
        if v.id~=row.id then v=row.holders[1] end
        local detailY=y+p*.35
        local icon=v.ready and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\AvailableQuestIcon"
        local detail=parts.detail(row.title,v.area.." · "..v.type.." · "..v.name,summary(v)..(v.tracked and " · rastreada" or ""),icon,"ffd100",inner,detailY,content,r*1.6)
        detailY=parts.flow(detailY,detail.detailHeight)+g.rowGap
        local description=v.description or (not st.fixture and Q.Description(v.id))
        if description and description~="" then
            detail.description=detail.description.."\n"..description
            local used=parts.quote(description,inner,detailY,content,r*1.8,"winRowNote",st.theme.ink)
            detailY=parts.flow(detailY,used)+g.rowGap
        elseif not st.fixture then
            label("Texto da missão indisponível no registro ativo",inner,detailY,content,"winRowNote",st.theme.inkSoft)
            detailY=parts.flow(detailY,r*.55)+g.rowGap
        end
        local linkRows=v.links or Q.AchievementLinks(v)
        local reward=rewards(v)
        local gap=g.rowGap
        local objectiveH=g.objective+gap
        local personH=g.person+gap
        local heading=r*.78
        local roster=st.stats.holders[row.id] or row.holders
        if st.fixture and st.fixture.people then
            local known={}
            local example={}
            for _,holder in ipairs(roster) do known[holder.name]=holder end
            for _,person in ipairs(st.fixture.people) do example[#example+1]=known[person.name] or person end
            roster=example
        end
        local linkCount=math.min(#linkRows,math.max(1,math.floor((bottom-detailY-heading*3-objectiveH-personH-h-(reward and r*.8 or 0))/(2*objectiveH))))
        local slots=math.max(1,math.floor((bottom-detailY-heading*2-(linkCount>0 and heading+linkCount*objectiveH or 0)-personH-h-(reward and r*.8 or 0)-gap*2)/objectiveH))
        local pages=math.max(1,math.ceil(#v.objectives/slots))
        st.page=st.page%pages
        if #v.objectives>0 then
            label("OBJETIVOS",inner,detailY,content,"winGroup",st.theme.inkSoft)
            if pages>1 then parts.action("Objetivos "..(st.page+1).."/"..pages.." ›",inner+content*.62,detailY,content*.38,r*.43,function() st.page=(st.page+1)%pages; render() end) end
            detailY=parts.flow(detailY,heading)
            for index=st.page*slots+1,math.min((st.page+1)*slots,#v.objectives) do
                local o=v.objectives[index]
                local obj=v.texts[index]
                local title=obj and obj.text or "Carregando…"
                local count=o.total>0 and o.have.." / "..o.total or (o.done and "Concluído" or "Pendente")
                parts.objective(title,count,o.done,o.done and 1 or o.have/math.max(1,o.total),inner,detailY,content,g.objective,function() speak(title.." · "..count) end)
                detailY=parts.flow(detailY,g.objective)+gap
            end
        end
        if linkCount>0 then
            local linkPages=math.ceil(#linkRows/linkCount)
            st.linkPage=(st.linkPage or 0)%linkPages
            label("CONTA PARA",inner,detailY,content,"winGroup",st.theme.inkSoft)
            if linkPages>1 then parts.action("Mais ›",inner+content*.75,detailY,content*.25,r*.43,function() st.linkPage=st.linkPage+1; render() end) end
            detailY=parts.flow(detailY,heading)
            for index=st.linkPage*linkCount+1,math.min((st.linkPage+1)*linkCount,#linkRows) do
                local link=linkRows[index]
                local pct,have,need=Q.LinkProgress(link,v)
                local open=not st.fixture and function() if Q.Open(link) then UI.Toggle(false) end end
                local chapter=link.chapter or v.chapter or "Capítulo"
                parts.achievement(chapter,link.title,have and have.." / "..need or "Sem leitura",pct or 0,inner,detailY,content,g.objective,open)
                detailY=parts.flow(detailY,g.objective)+gap
            end
        end
        label("NA CONTA",inner,detailY,content,"winGroup",st.theme.inkSoft)
        local gridY=parts.flow(detailY,heading)
        local per=math.max(2,math.floor((bottom-gridY-h-(reward and r*.8 or 0)-gap)/personH)*2)
        local accountPages=math.max(1,math.ceil(#roster/per))
        st.accountPage=(st.accountPage or 0)%accountPages
        if accountPages>1 then parts.action("Mais ›",inner+content*.75,detailY,content*.25,r*.43,function() st.accountPage=st.accountPage+1; render() end) end
        detailY=gridY
        local cellW=(content-gap)/2
        local count=math.min(per,#roster-st.accountPage*per)
        for i=1,count do
            local person=roster[st.accountPage*per+i]
            local pct=person.objectives and math.floor(fraction(person)*100)
            local state=person.ready and "Pronta" or person.complete and "Concluída" or pct and ("No registro · "..pct.."%") or "Não iniciada"
            local selectPerson=pct and person~=v and function() st.detailHolder=person; st.page=0; render() end
            parts.person(person.name,state,pct and pct.."%" or "—",Kit.classColor(person.class) or person.classColor,inner+(i-1)%2*(cellW+gap),
                detailY+math.floor((i-1)/2)*personH,cellW,g.person,selectPerson,person==v,Kit.classIcon(person.class),pct and pct/100)
        end
        detailY=parts.flow(detailY,math.ceil(count/2)*personH-gap)+gap
        if reward then
            parts.pair("Recompensa",reward,inner,detailY,content,r*.68)
            detailY=parts.flow(detailY,r*.68)+gap
        end
        local cell=(content-gap*3)/4
        parts.action(v.tracked and "Rastreando" or "Rastrear",inner,detailY,cell,h,v.current and function() watch(v) end,v.tracked,"icon_i_nd_star",true)
        parts.action("Copiar link",inner+(cell+gap),detailY,cell,h,function() Kit.copyLink("https://www.wowhead.com/pt/quest="..v.id) end)
        parts.action("QR code",inner+2*(cell+gap),detailY,cell,h)
        parts.action("Mostrar no mapa",inner+3*(cell+gap),detailY,cell,h,not st.fixture and v.current and function() if Q.Map(v.id) then UI.Toggle(false) end end)
        parts.flow(detailY,h)
    else
        parts.empty("Nenhuma missão com estes filtros.",p,y+p,left,"rows")
        local center=(y+bottom)/2-r*.8
        parts.empty("Nenhuma missão para mostrar.",inner,center,content,"details",true)
        if st.query~="" or st.personFilter or st.mode~=1 then
            parts.action("Limpar busca",inner+content*.30,center+r*.8,content*.40,h,function()
                st.personFilter,st.mode,st.help=nil,1,false
                ui.search:ClearFocus(); UI.Query("")
            end)
        end
    end
    label(st.error or (st.busy and "Buscando…" or #st.rows.." missões · Setas selecionar · / buscar"),p,bottom+r*.05,w,"winStatNote")
end

-- 0.59.0: abas Histórias e Conta (Identidade/tela-1-jogo.html, .is-qlog; Dev/Missões.md, "Histórias e Conta").
local H=addon.QuestStories
local INK_DONE,INK_LOG="2bd94f","ffd100"
local function mark(region,object)
    local regions=ui.win.accountRegions
    local list=regions[region] or {}; regions[region]=list; list[#list+1]=object
end
local function altDown() local f=rawget(_G,"IsAltKeyDown"); return f~=nil and f()==true end
local function dwellTimer(seconds,callback)
    local timer=rawget(_G,"C_Timer")
    if timer and timer.NewTimer then return addon.Performance.Timer("QuestWindow.NewTimer",timer.NewTimer,seconds,callback) end
    -- Sem NewTimer, After sem cancelamento: o seletor ignora o disparo de uma espera que já acabou.
    if timer and timer.After then addon.Performance.Timer("QuestWindow.After",timer.After,seconds,callback) end
    return {}
end
local function selectStory(key)
    if not key or st.storyKey==key and st.rows[st.selected] and st.rows[st.selected].key==key then return end
    st.storyKey,st.chapterPage=key,0
    for i,row in ipairs(st.rows) do if row.key==key then st.selected=i end end
    render()
end
-- Detalhe por permanência (Interface/Dwell.lua): a história só vai para o painel com o mouse parado; Alt+clique fixa.
st.dwell=addon.Dwell.New({timer=dwellTimer,delay=function() return st.settings and read("detailDwell") end,
    select=function(key,_,reason)
        if reason=="unpin" then render(); return end
        selectStory(key)
    end})
local function storyPick(key)
    return function() if altDown() then st.dwell.Pin(key) else st.dwell.Click(key) end end,
        function(on) if on then st.dwell.Enter(key) else st.dwell.Leave(key) end end
end
function UI.Pinned() return (st.dwell.Pinned()) end

-- Leva ao Registro com a missão do personagem escolhida (botão Abrir e casa de porcentagem da Conta).
function UI.OpenQuest(quest,name)
    st.focusQuest={id=quest,name=name}
    st.stash[1]={query="",selected=1,offset=0}
    st.personFilter,st.mode=nil,1
    UI.SetTab(1,true)
end
local function openAchievement(story)
    if st.fixture then speak("Ver em Conquistas: "..story.name); return end
    if Q.Open({tab=3,id=story.id}) then UI.Toggle(false) end
end

local function storyHelp(inner,y,content,lines)
    for i,v in ipairs(lines) do label(v,inner,y+st.geometry.row*(i-.85),content,"winRowNote") end
end

local function renderStories()
    local g=st.geometry
    local r,p,w=g.row,g.pad,g.w
    local h,gap=g.action,g.rowGap
    local y,bottom=g.listY,g.height-r*.80
    local left=w*.46
    st.listRight=p+left
    local x,width=left+2*p,w-left-p
    parts.search(p,g.searchY,w,g.search,"Buscar história, capítulo ou missão…  ( / )",nil,nil,function() st.help=not st.help; render() end)
    local counts=st.storyCounts or {0,0,0}
    local chipX=p
    for i,name in ipairs(H.STATUS) do
        chipX=chipX+parts.chip(name,counts[i],chipX,g.chipY,w/3-r*.13,g.chip,function() st.storyStatus=i; UI.Refresh(true) end,st.storyStatus==i)
    end
    label(#st.rows..(#st.rows==1 and " história" or " histórias"),p+w*.80,g.resultY,w*.20,"winRowNote",st.theme.inkSoft)
    parts.panel(x,y,width,bottom-y)
    local rowH,top=g.progressRowHeight,y
    st.visible=0
    for n=st.offset+1,#st.rows do
        if top+rowH>bottom then break end
        local row=st.rows[n]
        local story,sum=row.story,row.summary
        local click,hover=storyPick(row.key)
        parts.row({title=story.name,subtitle="Conquista de missões · "..sum.have.." / "..sum.total.." "..sum.unit,
            icon=story.icon or "Interface\\Icons\\achievement_quests_completed_08",color="ffd100",
            value=(story.points or 0)>0 and tostring(story.points) or nil,fraction=sum.fraction,selected=n==st.selected,
            star=false,select=click,hover=hover},p,top,left,rowH)
        st.visible=st.visible+1
        top=top+rowH+gap
    end
    local inner,content=x+p,width-p*2
    local row=st.rows[st.selected]
    if st.help then
        storyHelp(inner,y,content,{"palavras, sem precisar de acento","-palavra · exclui o que tiver a palavra",
            "Mouse parado · mostra a história no painel","Alt+clique · fixa; de novo, solta","Abrir · leva ao Registro de quem tem a missão"})
    elseif row then
        local story,sum=row.story,row.summary
        local pinned=st.dwell.Pinned()==row.key
        local status=(sum.complete and "Concluída" or ("Em andamento · "..sum.have.." de "..sum.total))..
            ((story.points or 0)>0 and (" · "..story.points.." pontos") or "")..(pinned and " · fixada · Alt+clique solta" or "")
        local detailY=y+p*.35
        local detail=parts.detail(story.name,"Conquista de missões · "..(story.account~=false and "progresso ligado à conta" or "progresso do personagem"),
            status,story.icon or "Interface\\Icons\\achievement_quests_completed_08","ffd100",inner,detailY,content,r*1.6)
        detailY=parts.flow(detailY,detail.detailHeight)+gap
        local text=(story.description or "")..(story.meta and "" or " Cada capítulo termina numa missão; vale a de qualquer personagem da conta.")
        if text:match("%S") then
            detail.description=detail.description.."\n"..text
            local used=parts.quote(text:gsub("^%s+",""),inner,detailY,content,r*1.8,"winRowNote",st.theme.ink)
            detailY=parts.flow(detailY,used)+gap
        end
        local heading=r*.78
        local nodeH=parts.chapterHeight(g.person)
        local actionsH=h+gap
        local slots=math.max(1,math.floor((bottom-detailY-heading-actionsH-gap)/(nodeH+gap)))
        local pages=math.max(1,math.ceil(#story.chapters/slots))
        st.chapterPage=(st.chapterPage or 0)%pages
        st.chapterSlots,st.chapterPages=slots,pages
        label(story.meta and "CONQUISTAS" or "CAPÍTULOS",inner,detailY,content,"winGroup",st.theme.inkSoft)
        if pages>1 then
            parts.action("Capítulos "..(st.chapterPage+1).."/"..pages.." ›",inner+content*.58,detailY,content*.42,r*.43,
                function() st.chapterPage=(st.chapterPage+1)%pages; render() end)
        end
        detailY=parts.flow(detailY,heading)
        local first,last=st.chapterPage*slots+1,math.min((st.chapterPage+1)*slots,#story.chapters)
        local previous
        for index=first,last do
            local chapter=story.chapters[index]
            local node=H.Chapter(st.storyModel,chapter)
            local action,actionLabel
            if node.open then
                local open=node.open
                action,actionLabel=function() UI.OpenQuest(open.quest,open.name) end,"Abrir"
            elseif node.story then
                local key=node.story
                action,actionLabel=function()
                    if not st.storyCounts or st.storyStatus~=1 or st.query~="" then st.storyStatus=1; st.query=""; ui.search:SetText("") end
                    st.dwell.Clear(); st.storyKey,st.chapterPage=key,0; UI.Refresh(true)
                end,"Capítulos"
            end
            local b,used=parts.chapter(chapter.name or "",node.sub,node.state,node.fraction,inner,detailY,content,nodeH,action,actionLabel)
            -- Linha do tempo: o vão entre dois capítulos liga os marcadores (verde depois de um capítulo concluído).
            if previous then
                local line=object("bar")
                local cx=inner+nodeH*.16+math.min(nodeH*.42,b.icon:GetWidth())/2
                Kit.anchor(line,ui.win.body,cx-1,detailY-gap,2,gap)
                line:SetColorTexture(1,1,1,1)
                Kit.tint(line,previous=="done" and INK_DONE or st.theme.inkSoft,previous=="done" and .8 or .35)
                line:Show()
            end
            previous=node.state
            mark("details",b)
            detailY=parts.flow(detailY,used)+gap
        end
        local cell=(content-gap)/2
        parts.action("Ver em Conquistas",inner,detailY,cell,h,function() openAchievement(story) end,nil,nil,true)
        if story.reward then label("Recompensa: "..story.reward,inner+cell+gap,detailY+h*.2,cell,"winRowNote",st.theme.ink) end
        parts.flow(detailY,h)
    else
        parts.empty("Nenhuma história com estes filtros.",p,y+p,left,"rows")
        local center=(y+bottom)/2-r*.8
        parts.empty(#(st.storyModel and st.storyModel.stories or {})==0 and "Nenhuma conquista de missão lida ainda." or "Nada para mostrar.",
            inner,center,content,"details",true)
        if st.query~="" or st.storyStatus~=1 then
            parts.action("Limpar busca",inner+content*.30,center+r*.8,content*.40,h,function()
                st.storyStatus,st.help=1,false
                ui.search:ClearFocus(); UI.Query("")
            end)
        end
    end
    label(st.error or (#st.rows.." histórias · Setas selecionar · Alt+clique fixa · / buscar"),p,bottom+r*.05,w,"winStatNote")
end

-- Casa da tabela: concluída (✓), no registro (porcentagem, abre o Registro), não iniciada (ponto) ou sem registro (—).
local function cell(kind,char,quest,f,x,y,w,h)
    local who=char.name..": "
    if kind=="log" then
        local pct=math.floor(f*100)
        local b=parts.action(pct.."%",x+w*.10,y+h*.10,w*.80,h*.80,function() UI.OpenQuest(quest,char.name) end)
        b.label:SetJustifyH("CENTER")
        b.description=who..pct.."% · abrir no registro"
        b.cellState="log"
        mark("rows",b)
        return b
    end
    local description=kind=="done" and "concluída" or kind=="unknown" and (H.UNREGISTERED.." · entre com o personagem para registrar") or H.NOT_STARTED
    local icon=kind=="done" and "icon_n_check" or kind=="none" and "ring9_1" or nil
    local b=button(kind=="unknown" and "—" or "",x,y,w,h,nil,false,who..description,icon)
    b.accountDisabled=true
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    b:SetEnabled(false)
    b.flat=true
    if icon then
        local size=math.min(h*(kind=="done" and .55 or .32),w*.5)
        Kit.anchor(b.icon,b,(w-size)/2,(h-size)/2,size,size)
        Kit.tint(b.icon,kind=="done" and INK_DONE or st.theme.inkSoft,kind=="done" and 1 or .55)
    end
    b.cellState=kind
    mark("rows",b)
    return b
end

local function renderAccount()
    local g=st.geometry
    local r,p,w=g.row,g.pad,g.w
    local h=g.action
    local model=st.storyModel or H.Model({})
    parts.search(p,g.searchY,w,g.search,"Buscar missão ou capítulo…  zona:  tipo:  ( / )",nil,nil,function() st.help=not st.help; render() end)
    local counts=st.accountCounts or {0,0,0}
    local chipX=p
    for i,name in ipairs(H.ACCOUNT_STATUS) do
        chipX=chipX+parts.chip(name,counts[i],chipX,g.chipY,w/3-r*.13,g.chip,function() st.accountStatus=i; UI.Refresh() end,st.accountStatus==i)
    end
    local total=st.accountTotal or 0
    label(total..(total==1 and " missão" or " missões"),p+w*.80,g.resultY,w*.20,"winRowNote",st.theme.inkSoft)
    local y,bottom=g.listY,g.height-r*.80
    local legendH=r*.80
    local tableBottom=bottom-legendH
    st.listRight=p+w
    parts.panel(p,y,w,tableBottom-y)
    local inner,content=p+p*.6,w-p*1.2
    if st.help then
        storyHelp(inner,y,content,{"palavras, sem precisar de acento","zona:zul · pela zona (categoria da história)",
            "tipo:historia · pelo tipo","-palavra · exclui o que tiver a palavra","Porcentagem · abre a missão no Registro"})
        return
    end
    -- Colunas: a primeira com a missão; uma por personagem. 0.59.1 (regra de legibilidade): cada coluna mede o nome
    -- inteiro no papel winSegment da escala (e o "N/35" em winRowNote) e só encolhe até esse mínimo, nunca abaixo do
    -- mínimo confortável r*2.5; os personagens que não cabem vão para a página seguinte ("Personagens x/y ›"), em
    -- vez de cortar nomes. A sobra da página se divide igualmente entre as colunas dela.
    local chars=model.chars
    local firstW=content*.34
    local avail=content-firstW
    local least=r*2.5
    -- Cabeçalho fixo dos personagens: fica no alto da tabela enquanto as linhas rolam por baixo. Ícone, nome e contagem
    -- empilhados, como no mockup; a altura vem da escala (nunca menor que a da 0.59.0).
    local personH=math.max(r*1.45*.82,parts.columnHeight())
    local headH=personH/.82
    local headY=y+p*.4
    local pageList,current,used={}, {},0
    for _,c in ipairs(chars) do
        local need=math.max(least,parts.columnWidth(c.name,(c.logCount or 0).."/"..H.MAX_LOG)+4)
        if #current>0 and used+need>avail then pageList[#pageList+1]=current; current,used={},0 end
        current[#current+1]={char=c,need=math.min(need,avail)}; used=used+math.min(need,avail)
    end
    if #current>0 then pageList[#pageList+1]=current end
    local pages=math.max(1,#pageList)
    st.colPage=(st.colPage or 0)%pages
    local shown,colX,colW={},{},{}
    local page=pageList[st.colPage+1] or {}
    local spare=0
    for _,entry in ipairs(page) do spare=spare+entry.need end
    spare=#page>0 and (avail-spare)/#page or 0
    local cx=inner+firstW
    for i,entry in ipairs(page) do
        shown[i]=entry.char; colX[i]=cx; colW[i]=entry.need+spare; cx=cx+colW[i]
    end
    st.colPages,st.colShown=pages,#shown
    label("MISSÃO",inner,headY+headH*.30,firstW*.6,"winGroup",st.theme.inkSoft)
    if pages>1 then
        parts.action("Personagens "..(st.colPage+1).."/"..pages.." ›",inner,headY+headH*.62,firstW-r*.4,r*.50,
            function() st.colPage=(st.colPage+1)%pages; render() end)
    end
    for i,c in ipairs(shown) do
        local color=Kit.classColor(c.class) or c.color
        -- Dica: nome, reino e classe, depois o registro (0.59.1).
        local who=c.name..(c.realm and c.realm~="" and (" · "..c.realm) or "")
        local b=parts.columnHead(c.name,(c.logCount or 0).."/"..H.MAX_LOG,color and Kit.readableClass(color),
            c.icon or Kit.classIcon(c.class),colX[i]+2,headY,colW[i]-4,personH,
            who.."\n"..H.ClassName(c.class).." · "..(c.logCount or 0).." de "..H.MAX_LOG.." missões no registro"
            ..(c.registered and "" or " · "..H.UNREGISTERED))
        mark("details",b)
    end
    local bodyTop=headY+headH
    local divider=object("bar")
    Kit.anchor(divider,ui.win.body,inner,bodyTop-2,content,1)
    divider:SetColorTexture(1,1,1,1); Kit.tint(divider,st.theme.metal,.45); divider:Show()
    local rowH=r*1.02
    local visible=math.max(1,math.floor((tableBottom-p*.4-bodyTop)/rowH))
    st.visible=visible
    st.offset=math.max(0,math.min(st.offset,#st.rows-visible))
    local top=bodyTop
    for n=st.offset+1,math.min(#st.rows,st.offset+visible) do
        local line=st.rows[n]
        if line.kind=="section" then
            local b=parts.group(line.story.name,line.have.." / "..line.total.." concluídas na conta",nil,inner,top+rowH*.08,content,rowH*.84)
            mark("rows",b)
        else
            local title=line.title or Q.Title(line.quest,true) or "Carregando…"
            local name=title..(line.chapter and line.chapter~=title and (" · "..line.chapter) or "")
            local fs=label(name,inner+r*.2,top+rowH*.22,firstW-r*.4,"winRowNote",st.theme.ink)
            mark("rows",fs)
            for i,c in ipairs(shown) do
                local kind,f=H.Cell(c,line.quest)
                local cw=colW[i]*.64
                cell(kind,c,line.quest,f,colX[i]+(colW[i]-cw)/2,top+rowH*.08,cw,rowH*.84)
            end
        end
        top=top+rowH
    end
    if #st.rows==0 then
        parts.empty(#model.stories==0 and "Nenhuma conquista de missão lida ainda." or "Nenhuma missão com estes filtros.",inner,bodyTop+r*.4,content,"rows",true)
    elseif #st.rows>visible then
        label((st.offset+1).."–"..math.min(#st.rows,st.offset+visible).." de "..#st.rows,p+w*.70,tableBottom+legendH*.12,w*.30,"winRowNote",st.theme.inkSoft)
    end
    -- Legenda.
    local lx,ly=p,tableBottom+legendH*.12
    local size=legendH*.42
    for _,entry in ipairs({{"icon_n_check",INK_DONE,"concluída"},{nil,nil,"60 · no registro (clique para abrir)"},
        {"ring9_1",st.theme.inkSoft,H.NOT_STARTED},{nil,nil,"— · "..H.UNREGISTERED}}) do
        if entry[1] then
            local t=object("bar")
            Kit.symbol(t,entry[1],entry[2]); Kit.anchor(t,ui.win.body,lx,ly+legendH*.08,size,size); t:Show()
            lx=lx+size*1.4
        end
        local fs=label(entry[3],lx,ly,w*.22,"winRowNote",st.theme.inkSoft)
        mark("details",fs)
        ui.win.accountLegend=ui.win.accountLegend+1
        lx=lx+math.min(w*.22,fs:GetUnboundedStringWidth()+r*.2)+r*.5
    end
    label(st.error or (total.." missões · Roda rola · / buscar"),p,bottom+r*.05,w,"winStatNote")
end

render=function()
    if not ui.root or not ui.root:IsShown() or not st.geometry or combat() then return end
    st.renders=(st.renders or 0)+1
    ui.used,st.controls={},{}
    parts.begin()
    local g=st.geometry
    ui.win.accountFlowMargin=g.pad
    local stats=st.stats or EMPTY_STATS
    ui.win.AccountHeading(stats.all.." missões nos registros de "..#stats.names.." personagens · "..stats.achievements.." conquistas de missão ligadas",stats.tracked)
    local stories=st.storyModel and #st.storyModel.stories or #(st.fixture and st.fixture.stories and st.fixture.stories.stories or addon.Achievements.stories or {})
    parts.tabs({{title="Registro",count=stats.all,action=function() UI.SetTab(1) end},
        {title="Histórias",count=stories,action=function() UI.SetTab(2) end},
        {title="Conta",action=function() UI.SetTab(3) end}},g.pad,0,g.w,g.tab,st.tab,read("reduceMotion")~=true)
    -- 0.59.1: a auditoria de estrutura (Window.Audit) exige as peças da aba à vista.
    ui.win.qlogPanel=st.tab==2 and "stories" or st.tab==3 and "account" or "log"
    ui.win.accountLegend=0
    if st.tab==2 then renderStories() elseif st.tab==3 then renderAccount() else renderLog() end
    for kind,list in pairs(ui.objects) do
        for i=(ui.used[kind] or 0)+1,#list do
            if kind=="panel" then list[i].SetShown(false) else list[i]:Hide() end
        end
    end
    paintFocus(false)
end

-- Entrada das abas Histórias e Conta: a do exemplo (autoteste) ou a dos dados gravados da conta.
local function storyInput()
    if st.fixture then return st.fixture.stories or {stories={},chars={}} end
    return H.Input()
end
local function settleStories(keep)
    if not st.storyModel then st.storyModel=H.Model(storyInput()) end
    local model=st.storyModel
    if st.tab==2 then
        local rows,counts,err=H.StoryRows(model,st.query,st.storyStatus)
        st.rows,st.storyCounts,st.error=rows,counts,err and err.message
        local index
        for i,row in ipairs(rows) do if row.key==st.storyKey then index=i end end
        if not index then index=1; st.storyKey=rows[1] and rows[1].key end
        st.selected=index
        st.offset=math.max(0,math.min(keep and st.offset or 0,index-1))
        if st.visible and st.visible>0 and index>st.offset+st.visible then st.offset=index-st.visible end
    else
        local rows,counts,total,err=H.AccountRows(model,st.query,st.accountStatus)
        st.rows,st.accountCounts,st.accountTotal,st.error=rows,counts,total,err and err.message
        st.selected=1
        if not keep then st.offset=0 end
    end
    st.suggestions,st.busy={},false
end
-- Registro: a missão pedida por Abrir (Histórias) ou pela casa da Conta fica escolhida, no personagem pedido.
local function settleFocus()
    local focus=st.focusQuest
    if not focus then return end
    st.focusQuest=nil
    for n,row in ipairs(st.rows) do
        if row.id==focus.id then
            st.selected,st.offset=n,math.max(0,n-1)
            for _,holder in ipairs(row.holders) do if holder.name==focus.name then st.detailHolder=holder end end
            return
        end
    end
end

function UI.Refresh(keep)
    if not ui.root or not ui.root:IsShown() or not st.geometry or combat() then return end
    st.generation=st.generation+1
    local gen=st.generation
    local tab=st.tab
    local start
    -- O Registro sempre é lido: o cabeçalho da janela mostra os números dele em todas as abas.
    local logQuery=tab==1 and st.query..(st.personFilter and " @"..st.personFilter or "") or ""
    local job=coroutine.create(function()
        return Q.List(st.fixture,logQuery,tab==1 and st.mode or 1,function()
            if not st.fixture and debugprofilestop()-start>=2 then coroutine.yield() end
        end)
    end)
    st.busy=true
    local function step()
        if gen~=st.generation or not ui.root:IsShown() or combat() then return end
        start=not st.fixture and debugprofilestop()
        local ok,rows,suggestions,err,stats=coroutine.resume(job)
        if not ok then st.busy=false; error(rows) end
        if not rows then addon.Performance.Timer("QuestWindow.After2",C_Timer.After,0,function() safe(step) end); return end
        st.stats=stats
        if tab~=1 then
            settleStories(keep)
            render()
            return
        end
        table.sort(rows,function(a,b)
            if st.sort==1 and a.holders[1].area~=b.holders[1].area then return (a.holders[1].areaOrder or a.holders[1].area)<(b.holders[1].areaOrder or b.holders[1].area) end
            if st.sort==1 and st.fixture and st.fixture.defaultWho and a.holders[1].tracked~=b.holders[1].tracked then return a.holders[1].tracked end
            if st.sort==1 and a.holders[1].current~=b.holders[1].current then return a.holders[1].current==true end
            return a.title<b.title
        end)
        st.rows,st.suggestions,st.error,st.busy=rows,suggestions,err and err.message,false
        st.detailHolder=nil
        st.selected=keep and math.max(1,math.min(st.selected,#rows)) or 1
        st.offset=keep and math.min(st.offset,st.selected-1) or 0
        if not keep then st.page,st.linkPage,st.accountPage=0,0,0 end
        st.suggestion=1
        settleFocus()
        render()
    end
    step()
end
function UI.Reload()
    st.storyModel=nil
    if not st.fixture then safe(UI.Refresh,true) end
end
function UI.Query(q)
    st.query,st.help=q,false
    if q:find("@",1,true) then st.personFilter=nil end
    ui.search:SetText(q)
    UI.Refresh()
end
-- Troca de aba: busca, seleção e rolagem de cada aba ficam guardadas (st.stash) e voltam ao retornar.
function UI.SetTab(tab,force)
    if tab~=1 and tab~=2 and tab~=3 then return end
    if tab==st.tab and not force then return end
    if tab~=st.tab then
        st.stash[st.tab]={query=st.query,selected=st.selected,offset=st.offset}
        local saved=st.stash[tab] or {}
        st.query,st.selected,st.offset=saved.query or "",saved.selected or 1,saved.offset or 0
        st.tab=tab
    elseif st.stash[tab] then
        local saved=st.stash[tab]
        st.query,st.selected,st.offset=saved.query or "",saved.selected or 1,saved.offset or 0
    end
    st.help,st.rows,st.chapterPage=false,{},0
    if ui.search then ui.search:SetText(st.query) end
    UI.Refresh(true)
end
st.suggestions={}
st.stash,st.storyStatus,st.accountStatus={}, 1, 1
addon.Window.AccountNavigation(UI,st,ui,build,render,paintFocus,safe,read,speak,TITLE,PIECE,nil)
-- 0.59.0: estado lembrado de cada aba. As chaves comuns (query, selected, offset) são da aba aberta; as das outras vão
-- com prefixo (l, h, c). Filtros de Histórias (hSt) e de Conta (cSt) e a história escolhida (hSel) sempre.
local PREFIX={"l","h","c"}
function UI.SaveExtra()
    local out={hSt=st.storyStatus>1 and st.storyStatus or nil,cSt=st.accountStatus>1 and st.accountStatus or nil,hSel=st.storyKey}
    for tab,prefix in ipairs(PREFIX) do
        local saved=tab~=st.tab and st.stash[tab]
        if saved then
            if saved.query and saved.query~="" then out[prefix.."Q"]=saved.query end
            if (saved.offset or 0)>0 then out[prefix.."Off"]=saved.offset end
            if tab==1 and (saved.selected or 1)>1 then out.lSel=saved.selected end
        end
    end
    return out
end
function UI.LoadExtra(map)
    local function whole(value,most) return type(value)=="number" and value==math.floor(value) and value>=1 and value<=most end
    if whole(map.hSt,#H.STATUS) then st.storyStatus=map.hSt end
    if whole(map.cSt,#H.ACCOUNT_STATUS) then st.accountStatus=map.cSt end
    if type(map.hSel)=="string" and map.hSel:match("^a%d+$") then st.storyKey=map.hSel end
    st.stash={}
    for tab,prefix in ipairs(PREFIX) do
        if tab~=st.tab then
            local q,off,sel=map[prefix.."Q"],map[prefix.."Off"],map[prefix.."Sel"]
            st.stash[tab]={query=type(q)=="string" and q:sub(1,64) or "",offset=type(off)=="number" and off>=0 and math.floor(off) or 0,
                selected=whole(sel,1e6) and sel or 1}
        end
    end
end
-- A roda e as setas rolam a tabela da aba Conta (lista virtual); nas Histórias, a seleção é do teclado (com uma
-- história fixada, o painel fica com ela).
local scroll=UI.Scroll
function UI.Scroll(delta)
    if st.tab==3 then
        local most=math.max(0,#st.rows-(st.visible or 1))
        local offset=math.max(0,math.min(most,st.offset+delta))
        if offset~=st.offset then st.offset=offset; render() end
        return
    end
    if st.tab==2 and st.dwell.Pinned() then speak("História fixada · Alt+clique solta"); return end
    scroll(delta)
    if st.tab==2 and st.rows[st.selected] then st.storyKey,st.chapterPage=st.rows[st.selected].key,0 end
end
local useFixture=UI.UseFixture
function UI.UseFixture(data)
    useFixture(data)
    st.stash,st.storyStatus,st.accountStatus,st.storyKey,st.colPage,st.chapterPage={},1,1,nil,0,0
    st.storyModel,st.focusQuest=nil,nil
    st.dwell.Clear()
end
-- Histórias novas ou progresso novo nas conquistas: o modelo é refeito na próxima atualização.
local initialize=UI.Initialize
function UI.Initialize(settings,options)
    initialize(settings,options)
    local A=addon.Achievements
    if A and A.Subscribe and not st.subscribed then
        st.subscribed=true
        A.Subscribe(function() UI.Reload() end)
        A.Demand(function() return not st.fixture and ui.root and ui.root:IsShown() end)
    end
end
-- Fechar a janela solta a história fixada (como nas outras janelas com detalhe por permanência).
local toggle=UI.Toggle
function UI.Toggle(force)
    local result=toggle(force)
    if ui.root and not ui.root:IsShown() then st.dwell.Clear() end
    return result
end
function UI.Surface()
    if not ui.root then return {} end
    local parts=ui.win.Parts()
    return {root=ui.root,window=parts,frame=parts.frame,theme=st.theme and st.theme.key,
        tab=st.tab,geometry=st.geometry,rows=st.rows,selected=st.selected,controls=st.controls,regions=addon.Window.AccountRegions(ui.win),
        renders=st.renders or 0,storyKey=st.storyKey,storyCounts=st.storyCounts,accountCounts=st.accountCounts,
        offset=st.offset,visible=st.visible,model=st.storyModel,pinned=UI.Pinned(),query=st.query,
        storyStatus=st.storyStatus,accountStatus=st.accountStatus,chapterSlots=st.chapterSlots,chapterPages=st.chapterPages,
        colPages=st.colPages,colShown=st.colShown}
end
BINDING_NAME_NERDWOW_QUESTS=TITLE
function NerdWow_ToggleQuests() return UI.Toggle() end
