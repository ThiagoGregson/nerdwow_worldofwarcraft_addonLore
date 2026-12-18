local _,addon=...
local UI={ROOT="NerdWowQuestRegister"}
addon.QuestWindow=UI
local Q,Kit=addon.QuestRegister,addon.Window.Kit
local TITLE,PIECE="Missões","qlog"
local st={tab=1,selected=1,focus=1,query="",offset=0,mode=1,sort=1,page=0,rows={},chars={},generation=0}
local ui={}
local chips={"Todas","Prontas para entregar","Rastreadas"}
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
addon.Pieces.Register({ id = PIECE, title = TITLE, chapter = "bag", anchor = "BOTTOMRIGHT",
    bounds = UI.Bounds, area = function(w,h)
        local area=addon.AccountItemsUI.Area(w,h)
        area.right=w*.975
        return area
    end })


local build,object,fit,label,panel,button,paintFocus=addon.Window.AccountControls(UI,st,ui,safe,speak,PIECE)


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
    if v.money>0 then list[#list+1]=coins(v.money) end
    if v.xp>0 then list[#list+1]=v.xp.." EXP" end
    for _,r in ipairs(v.rewards) do
        local name=Q.RewardName(r)
        list[#list+1]=(r.choice and "Escolha · " or "")..(name or "Carregando…").." × "..r.count
    end
    return #list>0 and table.concat(list," · ") or "Sem recompensa informada"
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

local function render()
    if not ui.root or not ui.root:IsShown() or not st.geometry or combat() then return end
    ui.used,st.controls={},{}
    local g=st.geometry
    local r,p,w=math.min(g.row,(g.capacity+4)*g.row/14),g.pad,g.w
    local cap=math.floor((g.capacity+4)*g.row/r)-5
    local h,y,left=r*.9,r*4,w*.48
    local x,width=left+2*p,w-left-p
    local stats=st.stats or {all=0,ready=0,tracked=0,names={},people={}}
    ui.win.Total("Rastreando  "..stats.tracked)
    Kit.tab(ui.win,p,0,w*.33,h,st.theme,false)
    button("Registro  "..stats.all,p,0,w*.33,h,function() st.mode=1; UI.Query("") end,true,"Registro · limpar filtros")
    for i,name in ipairs({"Histórias","Conta"}) do
        local pos=p+w*(.34+(i-1)*.33)
        label(name.." · Em breve",pos+p,r*.15,w*.32-p,"winStatNote",st.theme.inkSoft)
    end
    st.typeset.font(ui.search,"winRow",st.theme.ink)
    Kit.search(ui.search,ui.win,p,r,w*.68,h,st.theme)
    ui.search:Show()
    if st.query=="" and not ui.search:HasFocus() then label("Buscar…  @nome  zona:  tipo:  /",p+h,r*1.16,w*.68-h,"winStatNote") end
    button(st.sort==1 and "Por zona" or "Por nome",p+w*.69,r,w*.23,h,function()
        st.sort=3-st.sort; UI.Refresh()
    end)
    button("?",p+w*.93,r,w*.07,h,function() st.help=not st.help; render() end,st.help,"Ajuda da busca")
    local names=stats.names
    local limit=math.min(4,#names)
    local pages=math.max(1,math.ceil(#names/4))
    st.people=(st.people or 0)%pages
    local chipW=w/(1+limit+(pages>1 and 1 or 0))
    local function person(name)
        UI.Query(((st.query.." "):gsub("@%S+%s*",""):gsub("%s+$",""))..(name and " @"..name or ""))
    end
    button("Todas  "..stats.all,p,r*2,chipW-3,h,function() person() end,not st.query:find("@")).chip=true
    for i=1,limit do
        local name=names[st.people*4+i]
        if name then
            button(name.."  "..stats.people[name],p+i*chipW,r*2,chipW-3,h,function() person(name) end,
                st.query:find("@"..name,1,true),name.." · "..stats.people[name],"icon_n_user").chip=true
        end
    end
    if pages>1 then button("Mais ›",p+5*chipW,r*2,chipW-3,h,function() st.people=st.people+1; render() end) end
    local counts={stats.all,stats.ready,stats.tracked}
    for i,name in ipairs(chips) do
        button(name.."  "..counts[i],p+(i-1)*w/3,r*3,w/3-3,h,function() st.mode=i; UI.Refresh() end,i==st.mode).chip=true
    end
    panel(x,y,width,cap*r)
    local stride=st.sort==1 and 2.65 or 1.92
    st.visible=math.max(1,math.floor(cap/stride))
    ui.win.questStar=nil
    local last,top=nil,y
    for i=1,st.visible do
        local n=st.offset+i
        local row=st.rows[n]
        if row then
            local v=row.holders[1]
            if st.sort==1 and v.area~=last then
                label(v.area,p,top,left,"winStatNote",st.theme.fx2 or st.theme.glow)
                last=v.area
                top=top+r*.78
            end
            local info=v.name..(#row.holders>1 and " +"..(#row.holders-1) or "").." · "..v.type
            local b=button(row.title,p,top,left-r,h,function()
                st.selected,st.page,st.who,st.help=n,0,0,false; render()
            end,n==st.selected,row.title.." · "..info.." · "..summary(v),v.ready and "icon_n_check" or "icon_i_mm_quest")
            b.row=true
            fit(b.label,row.title,"winRow",left-2*h-r*2.8,"ffd100")
            b.label:SetWidth(math.max(1,left-2*h-r*2.8))
            label(v.ready and "Pronta" or math.floor(fraction(v)*100).."%",p+left-r*3.6,top+r*.1,r*2.55,"winStatNote",v.ready and "67efae" or st.theme.ink)
            local star=button("",p+left-r,top,r,h,function() watch(v) end,v.tracked,v.tracked and "Parar rastreio" or "Rastrear","icon_i_nd_star")
            ui.win.questStar=star.icon
            Kit.tint(star.icon,v.tracked and "ffd100" or st.theme.inkSoft,v.tracked and 1 or .55)
            label(info,p+h,top+h,left-h,"winStatNote")
            Kit.meter(b,h,r*1.71,left-h-r,math.max(2,r*.07),fraction(v),"ffd100")
            top=top+r*1.86
        end
    end
    local row=st.rows[st.selected]
    if st.help then
        for i,v in ipairs({"@nome · personagem","zona:vale ou z:vale","tipo:campanha ou t:campanha","-palavra · excluir","prontas · para entregar","Tab · completar sugestão"}) do
            label(v,x+p,y+r*(i-.85),width-p*2,"winStatNote")
        end
    elseif ui.search:HasFocus() and #st.suggestions>0 then
        for i=1,math.min(cap,#st.suggestions) do
            local token=st.suggestions[i]
            button(token,x,y+(i-1)*r,width,h,function() UI.Accept(token) end,i==st.suggestion)
        end
    elseif row then
        local n=#row.holders
        local v=row.holders[st.who%n+1]
        local names={}
        for _,c in ipairs(row.holders) do names[#names+1]=c.name.." · "..summary(c) end
        local who=table.concat(names,"\n")
        local links=v.links or Q.Links(v)
        local header=button(row.title,x,y,width,h,function() speak(row.title.." · "..v.area.." · "..summary(v)) end,
            false,row.title,v.ready and "icon_n_check" or "icon_i_mm_quest")
        header.detail=true
        Kit.ink(header.label,"ffd100")
        label(v.area.." · "..v.type,x+p,y+r,width-2*p,"winStatNote")
        button(v.name.." · "..summary(v).."  "..(st.who%n+1).."/"..n.." ›",x,y+1.85*r,width,h,function()
            st.who=(st.who+1)%n; st.page=0; render()
        end,true,"Na conta · alternar personagem\n"..who,"icon_n_user")
        local per=cap-6
        local pages=math.max(1,math.ceil((#v.objectives+#links)/per))
        st.page=st.page%pages
        button("Objetivos e ligações · "..(st.page+1).."/"..pages,x,y+2.85*r,width,h,function()
            st.page=(st.page+1)%pages; render()
        end,false,"Próxima página de objetivos e ligações").flat=true
        local text=rewards(v)
        button(text,x,y+(cap-2)*r,width,h,function() speak(text) end,false,text,"icon_i_ck_cash")
        if v.current then
            button(v.tracked and "Rastreando" or "Rastrear",x,y+(cap-1)*r,width*.45,h,function() watch(v) end,
                v.tracked,nil,"icon_i_nd_star")
            button("Mostrar no mapa",x+width*.46,y+(cap-1)*r,width*.54,h,function()
                if not st.fixture and Q.Map(v.id) then UI.Toggle(false) end
            end,false,nil,"icon_i_mmap").primary=true
        else label("Ações no personagem ativo",x+p,y+(cap-1)*r,width-2*p,"winStatNote",st.theme.inkSoft) end
        for i=1,per do
            local index=st.page*per+i
            local o,link=v.objectives[index],links[index-#v.objectives]
            local top=y+(3+i)*r
            if o then
                local obj=v.texts[index]
                local title=obj and obj.text or "Carregando…"
                local detail=(o.total>0 and o.have.."/"..o.total.." · " or "")..title
                local b=button(detail,x,top,width,h,function() speak(detail) end,o.done,
                    (o.done and "Concluído · " or "Pendente · ")..detail,o.done and "icon_n_check" or "icon_i_mm_quest")
                b.objective=true
                Kit.tint(b.icon,o.done and "67efae" or st.theme.inkSoft,1)
                Kit.meter(b,h,h*.95,width-h-p,math.max(1,r*.055),o.done and 1 or o.have/math.max(1,o.total),"ffd100")
            elseif link then
                button("Coleções › "..link.title,x,top,width,h,function()
                    if not st.fixture and Q.Open(link) then UI.Toggle(false) end
                end)
            end
        end
    end
    label(st.error or (st.busy and "Buscando…" or #st.rows.." missões · Setas selecionar · / buscar"),p,
        y+r*(cap+.1),w,"winStatNote")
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
        return Q.List(st.fixture,st.query,st.mode,function()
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
            if st.sort==1 and a.holders[1].area~=b.holders[1].area then return a.holders[1].area<b.holders[1].area end
            if st.sort==1 and a.holders[1].current~=b.holders[1].current then return a.holders[1].current==true end
            return a.title<b.title
        end)
        st.rows,st.suggestions,st.error,st.busy=rows,suggestions,err and err.message,false
        st.selected=keep and math.max(1,math.min(st.selected,#rows)) or 1
        st.offset=keep and math.min(st.offset,st.selected-1) or 0
        if not keep then st.who,st.page=0,0 end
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
    ui.search:SetText(q)
    UI.Refresh()
end
st.suggestions,st.who={},0
addon.Window.AccountNavigation(UI,st,ui,build,render,paintFocus,safe,read,speak,TITLE,PIECE,nil)
function UI.Surface()
    if not ui.root then return {} end
    local parts=ui.win.Parts()
    return {root=ui.root,window=parts,frame=parts.frame,theme=st.theme and st.theme.key,
        tab=st.tab,geometry=st.geometry,rows=st.rows,selected=st.selected,controls=st.controls}
end
BINDING_NAME_NERDWOW_QUESTS=TITLE
function NerdWow_ToggleQuests() return UI.Toggle() end
