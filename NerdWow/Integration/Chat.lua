local _, addon = ...
local Chat, W, K = addon.Chat, addon.Window, addon.Window.Kit
local UI = { ROOT="NerdWowChat" }
addon.ChatUI = UI
local id, live = "chatWindow", Chat.New()
local settings, profiles, fixture, view
local function bounds(w,h,sizes)
    local width, height = math.min(w*.94, sizes.winRow*49), math.min(h*.65, sizes.winRow*34)
    return {left=w*.025, top=h-height-h*.16, width=width, height=height}
end
addon.Pieces.Register({id=id,title="Chat",chapter="corners",anchor="BOTTOMLEFT",bounds=bounds,
    resizable=true,minSize=addon.Pieces.Least(bounds,.76,.58)})

local function secret(value)
    return issecretvalue and issecretvalue(value)
end
local function readable(value)
    if not secret(value) then return value end
end
local function model() return fixture or live end
function UI.Fixture() return fixture ~= nil end
function UI.Unread() return model().Total() end
function UI.IsShown() return view and view.frame:IsShown() or false end

local function updateCounts()
    if addon.CornersUI then addon.CornersUI.ChatCount() end
    if not UI.IsShown() then return end
    local m = model()
    for i, button in ipairs(view.tabs) do
        local count = m.tabs[i].unread
        button.label:SetText(Chat.Tabs[i]..(count>0 and " "..count or ""))
        K.ink(button.label,i==m.active and view.theme.glow or view.theme.ink)
        button.line:SetShown(i==m.active)
    end
    local unread = m.tabs[m.active].unread
    view.latest:SetShown(not m.bottom and unread>0)
    if not m.bottom then view.protected:SetText(""); view.author:SetText("") end
    view.latest.label:SetText(unread==1 and "1 nova" or unread.." novas")
end

local function append(row)
    if row.protected then
        view.log:AddMessage("Mensagem protegida pelo jogo.",1,.8,.4)
        return
    end
    local color = ChatTypeInfo and ChatTypeInfo[row.kind]
    local name = row.battleNetToken and row.sender or row.sender:gsub("|","||")
    if row.color then name = "|cff"..row.color..name.."|r" end
    local prefix = "|cffb5acbf"..row.time.."|r ["..row.channel.."] "
    local text
    if row.kind=="TEXT_EMOTE" then
        text=prefix..row.text
    else
        local separator=row.kind=="EMOTE" and " " or ": "
        text=prefix..name..separator..row.text
    end
    if row.mention then
        view.log:AddMessage("|cffffd06b! |r"..text,1,.84,.52)
    else
        view.log:AddMessage(text,color and color.r or .91,color and color.g or .87,color and color.b or .96)
    end
end

local function render()
    local m = model()
    view.log:Clear()
    view.protected:SetText("")
    view.author:SetText("")
    local count = 0
    for _,row in ipairs(m.tabs[m.active].rows) do
        if m.Matches(row) then append(row); count=count+1 end
    end
    view.empty:SetText(m.query=="" and "Nenhuma mensagem nesta aba ainda." or "Nada encontrado.")
    view.empty:SetShown(count==0)
    view.log:ScrollToBottom()
    updateCounts()
end

local function selectTab(index,query)
    model().Select(index,query)
    if not fixture then settings.Set("chatTab",index) end
    render()
end

local function onScroll()
    local m = model()
    m.bottom = view.log:AtBottom()
    m.Read()
    updateCounts()
end

local function layout()
    if not UI.IsShown() then return end
    local sizes = addon.FontAPI.Scale(settings.Read("textSize"))
    local screenW,screenH = UIParent:GetWidth(), UIParent:GetHeight()
    local pos = addon.Pieces.Place(id,screenW,screenH,sizes,fixture and {} or W.Effective(profiles.Pieces()),
        {scale=settings.Read("interfaceScale"),alpha=settings.Read("pieceAlpha")})
    if not fixture and addon.CornersUI then
        local blocked=addon.CornersUI.ChatRects(screenW,screenH)
        local native=addon.Corners.Union(blocked)
        if native and addon.Corners.Overlap(pos,native)>0 then
            local choices={pos}
            addon.Corners.AddPopupGaps(choices,{native},pos.width,pos.height,8)
            local best=addon.Corners.Pick(choices,blocked,{width=screenW,height=screenH},0)
            pos.left,pos.top=best.left,best.top
        end
    end
    local f, k = view.frame, pos.scale
    local w,h = pos.width/k,pos.height/k
    local t = addon.DialogueThemes.Resolve(nil,nil,addon.DialogueThemes.Fixed(settings.Get()))
    view.theme=t
    f:SetScale(k)
    K.anchor(f,UIParent,pos.left/k,pos.top/k,w,h)
    local em = sizes.winRow
    local pad, line = em*.85, em*2
    local function font(object,role,color)
        addon.FontAPI.Apply(object,role,sizes[role])
        if color then K.ink(object,color) end
    end
    view.bg.Place(0,0,w,h,pad)
    view.bg.Color(t.cover1,.97,t.cover2,.99)
    view.edge.Place(0,0,w,h,pad,2)
    view.edge.Color(t.metal,.86)
    K.anchor(view.head,f,pad,pad,w-pad*2-line*3,line)
    font(view.title,"winRow",t.metalHi or t.metal)
    K.anchor(view.pin,f,w-pad-line*3,pad,line*2,line)
    K.anchor(view.close,f,w-pad-line,pad,line,line)
    font(view.pin.label,"winRow",settings.Read("chatPinned") and t.glow or t.inkSoft)
    font(view.close.label,"winRow",t.ink)
    local tabW=(w-pad*2)/#Chat.Tabs
    for i,b in ipairs(view.tabs) do
        K.anchor(b,f,pad+(i-1)*tabW,pad+line,tabW,line)
        font(b.label,"winBadge",t.ink)
        K.tint(b.line,t.glow)
    end
    K.anchor(view.search,f,pad,pad+line*2,w-pad*2,line)
    font(view.search,"winRowNote",t.ink)
    font(view.hint,"winRowNote",t.inkSoft)
    K.tint(view.searchBg,t.cover2)
    K.anchor(view.log,f,pad,pad+line*3+4,w-pad*2,h-pad*2-line*4-4)
    font(view.log,"winRowNote")
    font(view.empty,"winRowNote",t.inkSoft)
    K.anchor(view.author,f,pad,h-pad-line,w*.27,line)
    font(view.author,"winRowNote",t.metalHi or t.metal)
    K.anchor(view.protected,f,pad+w*.29,h-pad-line,w*.71-pad*2,line)
    font(view.protected,"winRowNote",t.ink)
    K.anchor(view.latest,f,w-pad-em*10,h-pad-line,em*10,line)
    font(view.latest.label,"winBadge",t.glow)
    view.window.PlaceGrips(w,h)
    updateCounts()
end

local function build()
    local f = CreateFrame("Frame",UI.ROOT,UIParent)
    f:Hide()
    f:SetFrameStrata("HIGH")
    f:EnableMouse(true)
    view={frame=f,tabs={},window={id=id,parent=f,frame=f,resizable=true}}
    view.bg=K.roundRect(f,"BACKGROUND",0,1)
    view.edge=K.ringRect(f,"BORDER",0,"ring9_1")
    view.head=CreateFrame("Frame",nil,f)
    view.title=K.label(view.head)
    view.title:SetPoint("LEFT")
    view.title:SetText("Chat")
    W.Handle(view.window,view.head,UIParent,id)
    W.Grips(view.window,f,{Settings=settings,Relayout=layout})
    local function button(text,action)
        local b=CreateFrame("Button",nil,f)
        b.label=K.label(b)
        b.label:SetPoint("CENTER")
        b.label:SetText(text)
        b:SetScript("OnClick",action)
        return b
    end
    view.close=button("×",function() UI.Toggle(false) end)
    view.pin=button("Fixar",function()
        if not fixture then settings.Toggle("chatPinned") end
    end)
    view.pin:SetScript("OnEnter",function(b)
        GameTooltip:SetOwner(b,"ANCHOR_TOP")
        GameTooltip:SetText("Manter visível")
        GameTooltip:Show()
    end)
    view.pin:SetScript("OnLeave",function() GameTooltip:Hide() end)
    for i in ipairs(Chat.Tabs) do
        local b=button("",function() selectTab(i,view.search:GetText()) end)
        b.line=K.texture(b,"ARTWORK")
        b.line:SetPoint("BOTTOMLEFT",5,0)
        b.line:SetPoint("BOTTOMRIGHT",-5,0)
        b.line:SetHeight(2)
        view.tabs[i]=b
    end
    local search=CreateFrame("EditBox",nil,f)
    view.search=search
    search:SetAutoFocus(false)
    search:SetFontObject(GameFontNormal)
    search:SetMaxLetters(80)
    search:SetTextInsets(8,8,0,0)
    view.searchBg=K.texture(search,"BACKGROUND")
    view.searchBg:SetAllPoints()
    view.hint=K.label(search)
    view.hint:SetPoint("LEFT",8,0)
    view.hint:SetText("Buscar nesta aba")
    search:SetScript("OnEscapePressed",function(s) s:SetText(""); s:ClearFocus() end)
    search:SetScript("OnEnterPressed",function(s) s:ClearFocus() end)
    search:SetScript("OnTextChanged",function(s)
        view.hint:SetShown(s:GetText()=="")
        if UI.IsShown() then selectTab(model().active,s:GetText()) end
    end)
    local log=CreateFrame("ScrollingMessageFrame",nil,f)
    view.log=log
    log:SetFontObject(GameFontNormal)
    log:SetMaxLines(Chat.LIMIT)
    log:SetFading(false)
    log:SetHyperlinksEnabled(true)
    log:EnableMouse(true)
    log:EnableMouseWheel(true)
    log:SetScript("OnMouseWheel",function(s,delta)
        if delta>0 then s:ScrollUp() else s:ScrollDown() end
        onScroll()
    end)
    log:SetScript("OnHyperlinkClick",function(s,link,text,key)
        if secret(link) or secret(text) or secret(key) then return end
        local kind=link:match("^([%a]+):")
        if key=="LeftButton" and not IsShiftKeyDown() and not IsControlKeyDown() and not IsAltKeyDown() and (kind=="item" or kind=="spell"
            or kind=="quest" or kind=="achievement" or kind=="currency") then
            SetItemRef(link,text,key,s)
        end
    end)
    view.author=K.label(f)
    view.author:SetWordWrap(false)
    view.protected=K.label(f)
    view.protected:SetWordWrap(false)
    view.empty=K.label(f)
    view.empty:SetPoint("CENTER")
    view.latest=button("",function() log:ScrollToBottom(); onScroll() end)
    f:SetScript("OnHide",function()
        model().visible=false
        search:ClearFocus()
        search:SetText("")
        log:Clear()
        view.protected:SetText("")
        view.author:SetText("")
        updateCounts()
    end)
    f:SetScript("OnShow",function()
        model().visible=true
        layout()
        selectTab(model().active,"")
    end)
end

function UI.Toggle(force)
    if force==nil then force=not UI.IsShown() end
    if not force then
        if view then view.frame:Hide() end
        if not fixture and settings then settings.Set("chatPinned",false) end
        return true
    end
    if not settings or not profiles or not UIParent then return false end
    if not view then build() end
    view.frame:Show()
    return true
end

local function ownMessage(kind,sender,guid,player)
    if kind=="WHISPER_INFORM" or kind=="BN_WHISPER_INFORM" then return true end
    if kind=="WHISPER" or kind=="BN_WHISPER" then return false end
    local selfGUID=UnitGUID and readable(UnitGUID("player"))
    if type(guid)=="string" and guid~="" and type(selfGUID)=="string" and selfGUID~="" then return guid==selfGUID end
    if type(player)~="string" or player=="" then return false end
    if sender==player then return true end
    local getRealm=rawget(_G,"GetNormalizedRealmName")
    local realm=getRealm and readable(getRealm())
    return type(realm)=="string" and realm~="" and sender==player.."-"..realm
end

local function censored(lineID)
    local api=rawget(_G,"C_ChatInfo")
    if type(lineID)~="number" or not api or not api.IsChatLineCensored then return false end
    local ok,value=pcall(api.IsChatLineCensored,lineID)
    return not ok or secret(value) or value==true
end

-- Só o FontString recebe o valor secreto. A memória guarda um marcador sem conteúdo.
function UI.Receive(event,text,sender,_,_,_,_,zone,number,_,_,lineID,guid)
    local index,channel,kind=Chat.Route(event,readable(zone),readable(number))
    if not index then return end
    local protected=secret(text) or secret(sender)
    local row,player
    if protected then
        row={protected=true,own=kind=="WHISPER_INFORM" or kind=="BN_WHISPER_INFORM"}
    else
        if type(text)~="string" or type(sender)~="string" then return end
        local class
        guid=readable(guid)
        if type(guid)=="string" and guid:match("^Player%-") and GetPlayerInfoByGUID then
            local ok,_,token=pcall(GetPlayerInfoByGUID,guid)
            if ok then class=readable(token) end
        end
        row={text=text,sender=sender,channel=channel,kind=kind,time=date("%H:%M"),color=K.classColor(class)}
        player=readable(UnitName("player"))
        row.own=ownMessage(kind,sender,guid,player)
        row.censored=secret(lineID) or censored(lineID)
        row.battleNetToken=(kind=="BN_WHISPER" or kind=="BN_WHISPER_INFORM") and sender:match("^|Kq%d+|k$")~=nil
    end
    local show=live.Add(index,row,player and addon.Corners.Fold(player))
    if show==nil and not live.visible then return end
    if fixture then return end
    if show then
        view.empty:Hide()
        append(row)
        if live.bottom or row.own then
            view.log:ScrollToBottom()
            live.bottom=true
            live.Read()
        end
    end
    if protected and live.visible and live.active==index and live.query=="" and live.bottom then
        -- Falhas de exibição conservam apenas o aviso já presente no histórico.
        if not pcall(view.author.SetText,view.author,sender) or not pcall(view.protected.SetText,view.protected,text) then
            view.author:SetText("")
            view.protected:SetText("")
        end
    end
    updateCounts()
end

-- A cena usa outro modelo. O coletor continua recebendo eventos reais em live.
local reopen
function UI.UseFixture(index)
    if not index then
        if not fixture then return end
        UI.Toggle(false)
        fixture=nil
        updateCounts()
        if reopen then UI.Toggle(true) end
        return
    end
    if not fixture then reopen=UI.IsShown() end
    if view then view.frame:Hide() end
    fixture=Chat.New()
    for i in ipairs(Chat.Tabs) do
        local label=Chat.Tabs[i]
        local total=i==1 and 270 or 8
        for n=1,total do
            fixture.Add(i,{text="Expedição "..n.." com Aurora",sender="Ventobravo-ReinoDasMontanhas",
                channel=label:sub(1,2),kind="GUILD",color="69ccf0",time="18:42"},"aurora")
        end
    end
    fixture.Add(4,{protected=true})
    fixture.Select(index,"")
    UI.Toggle(true)
    if index==2 then
        view.search:SetText("expedicao 1")
        selectTab(index,"expedicao 1")
    elseif index==1 then
        view.log:ScrollUp()
        onScroll()
        if fixture.Add(1,{sender="Luz",text="A caminho",channel="F",kind="SAY",time="18:43"}) then
            append(fixture.tabs[1].rows[Chat.LIMIT])
        end
        updateCounts()
    end
    return view.frame,fixture.tabs[index],view.latest:IsShown()
end

function UI.Initialize(handle,profile)
    settings,profiles=handle,profile
    live.Select(settings.Read("chatTab"),"")
    if not UIParent then return end
    local frame=CreateFrame("Frame","NerdWowChatEvents")
    for _,event in ipairs(Chat.Events) do frame:RegisterEvent(event) end
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
    frame:RegisterEvent("UI_SCALE_CHANGED")
    frame:SetScript("OnEvent",function(_,event,...)
        if event=="PLAYER_ENTERING_WORLD" then
            if settings.Read("chatPinned") and not fixture then UI.Toggle(true) end
        elseif event=="DISPLAY_SIZE_CHANGED" or event=="UI_SCALE_CHANGED" then layout()
        else UI.Receive(event,...) end
    end)
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key=="profile" and not fixture then
                if view then view.frame:Hide() end
                live.Select(settings.Read("chatTab"),"")
                if settings.Read("chatPinned") then UI.Toggle(true) end
                return
            end
        end
        for _,key in ipairs(keys) do
            if key=="textSize" or key=="theme" or key=="themeAuto" or key=="pieces"
                or key=="chatPinned" or key=="interfaceScale" then layout(); return end
        end
    end)
end

BINDING_NAME_NERDWOW_CHAT="Abrir ou fechar o chat do NerdWow"
function NerdWow_ToggleChat() return UI.Toggle() end
