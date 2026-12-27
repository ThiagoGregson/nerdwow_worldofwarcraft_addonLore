local _,addon=...
local UI={ROOT="NerdWowProfessions"}
addon.ProfessionWindow=UI
local W,K,API=addon.Window,addon.Window.Kit,addon.ProfessionsAPI
local id,title="professionOverview","Profissões"
local st,ui={query="",offset=0,focus=1},{}
local function combat() return InCombatLockdown and InCombatLockdown()==true end
local function read(key) return st.settings.Read(key) end
local function safe(fn,...)
    local ok,fault=addon.DiagnosticAPI.Try(fn,...)
    if not ok then addon.DiagnosticAPI.Record("interface","professions_window_failed",fault,{stage="overview"}) end
    return ok
end
local function speak(value) W.SpeakFocus(read("orgSpeak"),value) end
local build,object,fit,label,_,button,paintFocus=W.AccountControls(UI,st,ui,safe,speak,id)

local design={width=1040,height=780,minWidth=760,minHeight=500}
local function bounds(w,h,sizes)
    local width,height=K.AccountSize(sizes,design,addon.AccountItemsUI.Room(w,h,addon.AccountItemsUI.Area,2.2))
    return {left=(w-width)/2,top=(h-height)/2,width=width,height=height}
end
addon.Pieces.Register({id=id,title=title,chapter="bag",anchor="CENTER",bounds=bounds,
    area=addon.AccountItemsUI.Area,resizable=true,minSize=addon.Pieces.Least(bounds,.75,.6)})

local function character()
    local list=st.data.characters
    for _,c in ipairs(list) do if c.guid==st.who then return c end end
    for _,c in ipairs(list) do if c.guid==st.data.current then return c end end
    return list[1]
end
local function name(c)
    return c.name..(c.realm and (" — "..c.realm) or "")
end
local function skillText(skill,base)
    if not skill then return "" end
    return (skill.expansion or (skill.id==base and "Linha básica" or ("Linha #"..skill.id))).." · "..skill.rank.." / "..skill.max
end
local function progress(parent,key,x,y,w,h,skill)
    local p=parent[key]
    if not p then
        p={bg=K.texture(parent,"ARTWORK",0),fill=K.texture(parent,"ARTWORK",1)}
        parent[key]=p
    end
    K.anchor(p.bg,parent,x,y,w,h)
    K.anchor(p.fill,parent,x,y,w*math.min(1,skill.rank/math.max(skill.max,1)),h)
    K.tint(p.bg,st.theme.cover2,1)
    K.tint(p.fill,st.theme.metalHi or st.theme.metal,1)
    p.bg:Show(); p.fill:Show()
end

local function render()
    if combat() or not st.geometry or not ui.root:IsShown() then return end
    ui.used,st.controls={},{}
    for _,b in ipairs(ui.objects.button or {}) do
        if b.profIcon then
            b.profIcon:Hide()
            for _,l in ipairs(b.profLabels) do l:Hide() end
            if b.profProgress then b.profProgress.bg:Hide(); b.profProgress.fill:Hide() end
        end
    end
    local g,t=st.geometry,st.theme
    local x,w,y,r=g.pad,g.w,0,g.row
    local c=character()
    local list={}
    local query=addon.ItemSearch.Fold(st.query)
    for _,entry in ipairs(st.data.characters) do
        if addon.ItemSearch.Fold(name(entry)):find(query,1,true) then list[#list+1]=entry end
    end
    local page=4
    st.maxOffset=math.max(0,#list-page)
    st.offset=math.max(0,math.min(st.offset,st.maxOffset))
    ui.win.AccountHeading(c and name(c) or "Nenhum personagem registrado",tostring(#st.data.characters))
    K.anchor(ui.search,ui.win.body,x+6,y,w*.57,r*.8)
    st.typeset.font(ui.search,"winRow",t.ink)
    ui.search:Show()
    button("Buscar personagem",x+w*.59,y,w*.41,r*.8,function() ui.search:SetFocus() end)
    y=y+r
    local gap=g.gap
    local chip=(w-3*gap)/4
    for i=1,page do
        local entry=list[st.offset+i]
        if entry then
            button(entry.name,x+(i-1)*(chip+gap),y,chip,r*.8,function()
                st.who,st.selected=entry.guid,nil
                UI.Refresh()
            end,c and c.guid==entry.guid,name(entry),K.classIcon(entry.class))
        end
    end
    if #list==0 then label("Nenhum personagem encontrado",x,y,w,"winRowNote",t.inkSoft) end
    y=y+r
    if st.maxOffset>0 then
        button("Anterior",x,y,chip,r*.8,function() UI.Scroll(-page) end)
        button("Próximos",x+chip+gap,y,chip,r*.8,function() UI.Scroll(page) end)
        label((st.offset+1).."–"..math.min(st.offset+page,#list).." de "..#list,x+2*(chip+gap),y+r*.18,chip*2)
        y=y+r
    end
    local width=(w-gap)/2
    local selected
    if c then
        for _,card in ipairs(c.cards) do
            if card.latest and (not selected or card.id==st.selected) then selected=card end
        end
        local at=c.at and addon.Wow.FormatTime(c.at)
        label(at and ("Registrado em "..at) or "Data do registro indisponível",x,y,w,"winRowNote",t.inkSoft)
        y=y+r*.65
        if not c.read then
            label("Entre com este personagem para confirmar as profissões sem registro.",x,y,w,"winRowNote",t.inkSoft)
            y=y+r*.65
        end
        local function cards(secondary)
            label(secondary and "SECUNDÁRIAS" or "PROFISSÕES PRINCIPAIS",x,y,w,"winGroup",t.inkSoft)
            y=y+r*.65
            local n=0
            for _,card in ipairs(c.cards) do
                if (card.kind==3)==secondary then
                    n=n+1
                    local xx=x+((n-1)%2)*(width+gap)
                    local yy=y+math.floor((n-1)/2)*r*1.9
                    local state=card.latest and skillText(card.latest,card.id) or c.read and "Não aprendida" or "Sem registro"

                    local b=button("",xx,yy,width,r*1.78,function()
                        if card.latest then st.selected=card.id; UI.Refresh() end
                    end,selected==card,card.name.." · "..state)
                    if not card.latest then
                        b.accountDisabled=true
                        b:SetEnabled(false)
                        if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
                    end
                    if not b.profIcon then b.profIcon=K.texture(b,"ARTWORK",0); b.profLabels={} end
                    b.profIcon:SetTexture(card.icon or 134400); b.profIcon:Show()
                    K.anchor(b.profIcon,b,gap,gap,r*.65,r*.65)
                    local tx=r*.65+2*gap
                    local lines={card.name,state,card.count~=nil and (card.count.." receitas conhecidas") or
                        card.latest and "Receitas sem leitura" or ""}
                    if #card.others>0 then lines[3]=lines[3]..(lines[3]~="" and " · " or "").."Também: "..table.concat(card.others,", ") end
                    b.description=b.description..(lines[3]~="" and (" · "..lines[3]) or "")
                    for i,value in ipairs(lines) do
                        local l=b.profLabels[i] or K.label(b)
                        b.profLabels[i]=l
                        fit(l,value,i==1 and "winRow" or "winRowNote",width-tx-gap,i==1 and t.ink or t.inkSoft)
                        K.anchor(l,b,tx,(i-1)*r*.4+gap)
                    end
                    if card.latest then progress(b,"profProgress",tx,r*1.48,width-tx-gap,r*.09,card.latest)
                    elseif b.profProgress then b.profProgress.bg:Hide(); b.profProgress.fill:Hide() end
                end
            end
            if n==0 then
                label(c.read and "Nenhuma profissão principal." or "Sem registro. Entre com este personagem para registrar as profissões.",
                    x,y,w,"winRowNote",t.inkSoft)
                y=y+r
            else y=y+math.ceil(n/2)*r*1.9 end
        end
        cards(false); cards(true)
    else
        label("Sem registro. Entre com um personagem para registrar as profissões.",x,y,w,"winRowNote",t.inkSoft)
        y=y+r
    end
    if selected then
        label("PERÍCIA POR EXPANSÃO · "..selected.name,x,y,w,"winGroup",t.inkSoft)
        y=y+r*.72
        for _,skill in ipairs(selected.skills) do
            label(skillText(skill,selected.id),x,y,w,"winRowNote",t.inkSoft)
            local bar=object("bar")
            K.anchor(bar,ui.win.body,x,y+r*.38,w*math.min(1,skill.rank/math.max(skill.max,1)),r*.09)
            K.tint(bar,t.metalHi or t.metal,1); bar:Show()
            y=y+r*.62
        end
        button("Ver receitas em Bolsas e profissões",x,y,w,r*.8,function()
            if st.fixture then return end
            if addon.BagsWindowUI.OpenProfession(c.guid,selected.id) then UI.Toggle(false) end
        end)
        y=y+r
    end
    for kind,items in pairs(ui.objects) do
        for i=(ui.used[kind] or 0)+1,#items do items[i]:Hide() end
    end
    ui.win.CanvasHeight(y+g.pad)
    st.character,st.card,st.matches=c,selected,#list
    paintFocus(false)
end

function UI.Refresh()
    if ui.root and ui.root:IsShown() then safe(render) end
end
function UI.Scroll(delta)
    if combat() then return end
    st.offset=math.max(0,math.min(st.maxOffset or 0,st.offset+delta))
    UI.Refresh()
end
function UI.Key(self,key)
    if combat() or #st.controls==0 then return end
    local handled=true
    if key=="ESCAPE" then UI.Toggle(false)
    elseif key=="/" then ui.search:SetFocus()
    elseif key=="TAB" then
        local step=IsShiftKeyDown and IsShiftKeyDown() and -1 or 1
        repeat st.focus=(st.focus-1+step)%#st.controls+1 until not st.controls[st.focus].accountDisabled
    elseif key=="UP" or key=="DOWN" or key=="PAGEUP" or key=="PAGEDOWN" then
        UI.Scroll((key=="UP" or key=="PAGEUP") and -4 or 4)
    elseif key=="ENTER" or key=="SPACE" then
        local b=st.controls[st.focus]
        if b and b.action and not b.accountDisabled then b.action() end
    else handled=false end
    if handled and self:IsShown() then st.keyboard=true; paintFocus(true) end
    self:SetPropagateKeyboardInput(not handled)
end
function UI.Layout()
    if combat() or not ui.root or not ui.root:IsShown() then return end
    local d=addon.DiagnosticAPI.Dimensions(UIParent)
    local sizes=addon.FontAPI.Scale(read("textSize"))
    local p=addon.Pieces.Place(id,d.viewportWidth,d.viewportHeight,sizes,st.pieces(),
        {scale=read("interfaceScale"),alpha=read("pieceAlpha")})
    if not p then return end
    local scale=p.scale
    ui.root:SetScale(scale); ui.root:SetAlpha(p.alpha or 1)
    local L=addon.WindowLayout.Window(d.viewportWidth/scale,d.viewportHeight/scale)
    L.x,L.top,L.width,L.height=p.left/scale,p.top/scale,p.width/scale,p.height/scale
    st.theme=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),nil,addon.DialogueThemes.Fixed(st.settings.Get()))
    local layout=ui.win.Render({layout=L,theme=st.theme,sizes=sizes,accountTextSize=read("textSize"),title=title,
        subtitle="Perícia registrada dos personagens da conta",accountCaption="Personagens",minBody=620})
    st.typeset=layout.typesetter
    ui.win.SetMotion(false,false)
    local row=52*layout.accountScale
    st.geometry={w=layout.innerWidth-row*.62,height=layout.bodyHeight,pad=row*.31,gap=row*.15,row=row,scale=layout.accountScale}
    st.data=st.fixture or API.Overview()
    if not st.who and st.offset==0 then
        for i,c in ipairs(st.data.characters) do
            if c.guid==st.data.current then st.offset=math.floor((i-1)/4)*4; break end
        end
    end
    render()
end
function UI.IsShown() return ui.root and ui.root:IsShown() or false end
local function watch()
    if ui.events then return end
    local events=CreateFrame("Frame")
    ui.events=events
    for _,event in ipairs({"PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED","ZONE_CHANGED_NEW_AREA"}) do
        events:RegisterEvent(event)
    end
    events:SetScript("OnEvent",function(_,event)
        if not UI.IsShown() then return end
        if event=="PLAYER_REGEN_DISABLED" then ui.root:EnableKeyboard(false); ui.search:ClearFocus()
        else ui.root:EnableKeyboard(true); safe(UI.Layout) end
    end)
end
function UI.Toggle(force)
    if force==nil then force=not UI.IsShown() end
    if not force then
        addon.FontAPI.Watch(nil,id)
        if ui.root then ui.root:Hide() end
        return true
    end
    if combat() or not st.settings or not CreateFrame then return false end
    build(); watch()
    st.who,st.selected,st.query,st.offset,st.focus,st.keyboard=nil,nil,"",0,1,false
    ui.search:SetText("")
    ui.root:Show(); ui.win.Show()
    ui.root:EnableKeyboard(true); ui.root:SetPropagateKeyboardInput(true)
    if not safe(UI.Layout) then
        addon.FontAPI.Watch(function() addon.FontAPI.Watch(nil,id); safe(UI.Layout) end,id)
    end
    return true
end
function UI.Initialize(settings,options)
    st.settings,st.pieces=settings,options.Pieces
    API.Listen(id,function(reason) if reason~="model" and UI.IsShown() then safe(UI.Layout) end end)
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key=="theme" or key=="themeAuto" or key=="textSize" or key=="interfaceScale" or key=="pieceAlpha"
                or key=="pieces" or key=="profile" then safe(UI.Layout); return end
        end
    end)
end
function UI.UseFixture(data)
    st.fixture=data
end
function UI.Fixture() return st.fixture~=nil end
function UI.Surface()
    return {root=ui.root,frame=ui.win and ui.win.Parts().frame,character=st.character,card=st.card,
        offset=st.offset,maxOffset=st.maxOffset,matches=st.matches,search=ui.search,controls=st.controls}
end
BINDING_NAME_NERDWOW_PROFESSIONS="Abrir visão geral de profissões"
function NerdWow_ToggleProfessions() return UI.Toggle() end
