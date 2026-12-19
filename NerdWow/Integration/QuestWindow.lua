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
    bounds = UI.Bounds, area = addon.CollectionsUI.Area, resizable = true, minSize = addon.Pieces.Least(UI.Bounds, .8, .6) })


local build,object,fit,label,panel,button,paintFocus=addon.Window.AccountControls(UI,st,ui,safe,speak,PIECE)
-- 0.55.0: filtros (Todas, Prontas, Rastreadas, Com conquista, Com projeto) e ordens (zona, nome) do estado lembrado.
UI.STATE={mode=5,sort=2}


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

local function render()
    if not ui.root or not ui.root:IsShown() or not st.geometry or combat() then return end
    ui.used,st.controls={},{}
    parts.begin()
    local g=st.geometry
    local total=g.height
    local r,p,w=g.row,g.pad,g.w
    ui.win.accountFlowMargin=p
    local h=g.action
    local y,bottom=g.questListY,total-r*.80
    local left=w*.46
    st.listRight=p+left
    local x,width=left+2*p,w-left-p
    local stats=st.stats or {all=0,ready=0,tracked=0,ach=0,project=0,names={},people={},classes={},achievements=0}
    ui.win.AccountHeading(stats.all.." missões nos registros de "..#stats.names.." personagens · "..stats.achievements.." conquistas de missão ligadas",stats.tracked)
    parts.tabs({{title="Registro",count=stats.all,action=function() st.mode=1; UI.Query("") end},
        {title="Histórias",count="Em breve"},{title="Conta",count="Em breve"}},p,0,w,g.tab,1,read("reduceMotion")~=true)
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
    for kind,list in pairs(ui.objects) do
        for i=(ui.used[kind] or 0)+1,#list do
            if kind=="panel" then list[i].SetShown(false) else list[i]:Hide() end
        end
    end
    paintFocus(false)
end

function UI.Refresh(keep)
    if not ui.root or not ui.root:IsShown() or not st.geometry or combat() then return end
    st.generation=st.generation+1
    local gen=st.generation
    local start
    local job=coroutine.create(function()
        local query=st.query..(st.personFilter and " @"..st.personFilter or "")
        return Q.List(st.fixture,query,st.mode,function()
            if not st.fixture and debugprofilestop()-start>=2 then coroutine.yield() end
        end)
    end)
    st.busy=true
    local function step()
        if gen~=st.generation or not ui.root:IsShown() or combat() then return end
        start=not st.fixture and debugprofilestop()
        local ok,rows,suggestions,err,stats=coroutine.resume(job)
        if not ok then st.busy=false; error(rows) end
        if not rows then C_Timer.After(0,function() safe(step) end); return end
        st.stats=stats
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
        render()
    end
    step()
end
function UI.Reload()
    if not st.fixture then safe(UI.Refresh,true) end
end
function UI.Query(q)
    st.query,st.help=q,false
    if q:find("@",1,true) then st.personFilter=nil end
    ui.search:SetText(q)
    UI.Refresh()
end
st.suggestions={}
addon.Window.AccountNavigation(UI,st,ui,build,render,paintFocus,safe,read,speak,TITLE,PIECE,nil)
function UI.Surface()
    if not ui.root then return {} end
    local parts=ui.win.Parts()
    return {root=ui.root,window=parts,frame=parts.frame,theme=st.theme and st.theme.key,
        tab=st.tab,geometry=st.geometry,rows=st.rows,selected=st.selected,controls=st.controls,regions=addon.Window.AccountRegions(ui.win)}
end
BINDING_NAME_NERDWOW_QUESTS=TITLE
function NerdWow_ToggleQuests() return UI.Toggle() end
