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


local function rewards(v)
    if v.reward then return v.reward end
    local list={}
    if v.money>0 then list[#list+1]=GetCoinTextureString(v.money) end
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

local function render()
    if not ui.root or not ui.root:IsShown() or not st.geometry or combat() then return end
    ui.used,st.controls={},{}
    local g=st.geometry
    local r,p,w=g.row,g.pad,g.w
    local h,y,left=r*.9,r*3,w*.41
    local x,width=left+2*p,w-left-p
    button("Registro",p,0,w*.27,h,function() st.mode=1; UI.Query("") end,true,"Registro · limpar filtros")
    for i,name in ipairs({"Histórias","Conta"}) do
        local pos=p+w*(.28+(i-1)*.36)
        panel(pos,0,w*.35,h)
        label(name.." · Em breve",pos+p,r*.15,w*.35-p,"winStatNote",st.theme.inkSoft)
    end
    st.typeset.font(ui.search,"winRow",st.theme.ink)
    Kit.anchor(ui.search,ui.win.body,p*2,r,w*.86,h)
    ui.search:Show()
    if st.query=="" and not ui.search:HasFocus() then label("Buscar missões  /",p*2,r*1.16,w*.8,"winStatNote") end
    button("?",p+w*.91,r,w*.09,h,function() st.help=not st.help; render() end,st.help,"Ajuda da busca")
    for i,name in ipairs(chips) do
        button(name,p+(i-1)*w/3,r*2,w/3-3,h,function() st.mode=i; UI.Refresh() end,st.mode==i)
    end
    panel(x,y,width,g.capacity*r)
    st.visible=math.floor(g.capacity/1.65)
    for i=1,st.visible do
        local n=st.offset+i
        local row=st.rows[n]
        if row then
            local v=row.holders[1]
            local top=y+(i-1)*r*1.65
            local info=v.name..(#row.holders>1 and " +"..(#row.holders-1) or "").." · "..summary(v)
            button((v.tracked and "[x] " or "")..row.title,p,top,left,h,function()
                st.selected,st.page,st.who,st.help=n,0,0,false; render()
            end,n==st.selected,row.title.." · "..info)
            label(info,p,top+h,left,"winStatNote")
        end
    end
    local row=st.rows[st.selected]
    if st.help then
        for i,v in ipairs({"@nome · personagem","zona:vale ou z:vale","tipo:campanha ou t:campanha","-palavra · excluir","prontas · para entregar","Tab · completar sugestão"}) do
            label(v,x+p,y+r*(i-.85),width-p*2,"winStatNote")
        end
    elseif ui.search:HasFocus() and #st.suggestions>0 then
        for i=1,math.min(g.capacity,#st.suggestions) do
            local token=st.suggestions[i]
            button(token,x,y+(i-1)*r,width,h,function() UI.Accept(token) end,i==st.suggestion)
        end
    elseif row then
        local n=#row.holders
        local v=row.holders[st.who%n+1]
        local names={}
        for _,c in ipairs(row.holders) do names[#names+1]=c.name.." · "..summary(c) end
        local who=table.concat(names,"\n")
        button(v.name.." · "..summary(v).."  "..(st.who%n+1).."/"..n.." ›",x,y,width,h,function()
            st.who=(st.who+1)%n; st.page=0; render()
        end,true,"Na conta · alternar personagem\n"..who)
        label(v.area.." · "..v.type,x+p,y+r*1.12,width-2*p,"winStatNote")
        local text=rewards(v)
        button(text,x,y+2*r,width,h,function() speak(text) end)
        local links=v.links or Q.Links(v)
        local per=g.capacity-4
        local pages=math.max(1,math.ceil((#v.objectives+#links)/per))
        st.page=st.page%pages
        button("Objetivos e ligações · "..(st.page+1).."/"..pages,x,y+3*r,width*.45,h,function()
            st.page=(st.page+1)%pages; render()
        end,false,"Próxima página de objetivos e ligações")
        if v.current then
            button(v.tracked and "Parar" or "Rastrear",x+width*.46,y+3*r,width*.23,h,function()
                if st.fixture then v.tracked=not v.tracked; UI.Refresh(true)
                elseif Q.Watch(v.id) then speak("Rastreio atualizado") else speak("Rastreio indisponível") end
            end,v.tracked)
            button("Mostrar no mapa",x+width*.7,y+3*r,width*.3,h,function()
                if not st.fixture and Q.Map(v.id) then UI.Toggle(false) end
            end)
        else label("Ações no personagem ativo",x+width*.48,y+3.15*r,width*.51,"winStatNote",st.theme.inkSoft) end
        for i=1,per do
            local index=st.page*per+i
            local o,link=v.objectives[index],links[index-#v.objectives]
            local top=y+(3+i)*r
            if o then
                local obj=v.texts[index]
                local title=obj and obj.text or "Carregando…"
                local detail=(o.done and "[x] " or "[ ] ")..(o.total>0 and o.have.."/"..o.total.." · " or "")..title
                button(detail,x,top,width,h,function() speak(detail) end,o.done)
            elseif link then
                button("Coleções › "..link.title,x,top,width,h,function()
                    if not st.fixture and Q.Open(link) then UI.Toggle(false) end
                end)
            end
        end
    end
    label(st.error or (st.busy and "Buscando…" or #st.rows.." missões · Setas selecionar · / buscar"),p,
        y+r*(g.capacity+.1),w,"winStatNote")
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
        local ok,rows,suggestions,err=coroutine.resume(job)
        if not ok then st.busy=false; error(rows) end
        if not rows then C_Timer.After(0,function() safe(step) end); return end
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
