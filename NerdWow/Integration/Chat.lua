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

local function options()
    local values={}
    for key,default in pairs(Chat.Defaults) do
        if fixture then values[key]=default else values[key]=settings.Read(key) end
    end
    if fixture and fixture.appearance then
        for key,value in pairs(fixture.appearance) do values[key]=value end
    end
    values.words=Chat.Words(values.chatWords)
    return values
end

local function displayName(name)
    if view.appearance.chatRealm then name=model().DisplayName(name) end
    return name:gsub("|","||")
end

local function append(row)
    if row.protected then
        view.log:AddMessage("Mensagem protegida pelo jogo.",1,.8,.4)
        return
    end
    local color = ChatTypeInfo and ChatTypeInfo[row.kind]
    local red,green,blue=color and color.r or .91,color and color.g or .87,color and color.b or .96
    if row.censored then
        view.log:AddMessage("|cffb5acbf"..row.time:sub(1,5).."|r ["..row.channel.."] "..row.text,red,green,blue)
        return
    end
    local style=view.appearance
    local prefix=""
    if style.chatTs~="off" then
        local clock=style.chatTs=="hms" and row.time or row.time:sub(1,5)
        prefix="|cffb5acbf"..clock.."|r "
    end
    local channel=style.chatAbbr and row.channel or Chat.ChannelName(row)
    if style.chatTagStyle=="pill" then
        local hex=string.format("%02x%02x%02x",math.floor(red*255),math.floor(green*255),math.floor(blue*255))
        prefix=prefix.."|cff"..hex.."‹"..channel.."›|r "
    else
        prefix=prefix.."["..channel.."] "
    end
    local text=prefix..row.text
    if row.kind~="TEXT_EMOTE" then
        local name=row.battleNetToken and row.sender or displayName(row.sender)
        if style.chatBrackets then name="["..name.."]" end
        if style.chatClass and row.color then
            local hex=row.color
            if style.chatBright then
                local r,g,b=K.rgb(hex)
                if .2126*r+.7152*g+.0722*b<.55 then hex=K.mix(hex,.4,"ffffff") end
            end
            name="|cff"..hex..name.."|r"
        end
        local separator=row.kind=="EMOTE" and " " or ": "
        text=prefix..name..separator..row.text
    end
    if Chat.Highlight(row,style.chatMention,style.words) then
        view.log:AddMessage("|cffffd06b! |r"..text,1,.84,.52)
    else
        if style.chatText=="white" then red,green,blue=1,1,1
        elseif style.chatText=="soft" then
            red,green,blue=red*.65+.35,green*.65+.35,blue*.65+.35
        end
        view.log:AddMessage(text,red,green,blue)
    end
end

local function render(preserve,offset)
    local m = model()
    view.log:Clear()
    if not preserve then
        view.protected:SetText("")
        view.author:SetText("")
    end
    local count = 0
    for _,row in ipairs(m.tabs[m.active].rows) do
        if m.Matches(row) then append(row); count=count+1 end
    end
    view.empty:SetText(m.query=="" and "Nenhuma mensagem nesta aba ainda." or "Nada encontrado.")
    view.empty:SetShown(count==0)
    view.log:ScrollToBottom()
    if type(offset)=="number" and view.log.SetScrollOffset then view.log:SetScrollOffset(offset) end
    updateCounts()
end

local layout
local function selectTab(index,query)
    model().Select(index,query)
    if not fixture then settings.Set("chatTab",index) end
    if view.input then layout() end
    render()
end

local function onScroll()
    local m = model()
    m.bottom = view.log:AtBottom()
    m.Read()
    updateCounts()
end

local function channels()
    local list={}
    local function add(kind,target,label)
        list[#list+1]={kind=kind,target=target,label=label or Chat.Names[kind]}
    end
    add("SAY")
    add("YELL")
    if fixture then
        add("PARTY"); add("GUILD"); add("CHANNEL",1,"1. Geral")
        return list
    end
    local function allowed(name,...)
        local fn=rawget(_G,name)
        return fn and readable(fn(...))==true
    end
    if allowed("IsInGroup") and not allowed("IsInRaid") then add("PARTY") end
    if allowed("IsInRaid") then add("RAID") end
    local instance=rawget(_G,"LE_PARTY_CATEGORY_INSTANCE")
    if instance and allowed("IsInGroup",instance) then add("INSTANCE_CHAT") end
    if allowed("IsInGuild") then
        add("GUILD")
        local guild=rawget(_G,"C_GuildInfo")
        if allowed("IsGuildLeader") or (guild and guild.IsGuildOfficer and readable(guild.IsGuildOfficer())==true) then
            add("OFFICER")
        end
    end
    local get=rawget(_G,"GetChannelList")
    local values=get and {get()} or {}
    for i=1,#values,3 do
        local number,name,disabled=readable(values[i]),readable(values[i+1]),readable(values[i+2])
        if type(number)=="number" and number>0 and type(name)=="string" and not disabled then
            add("CHANNEL",number,tostring(number)..". "..name:gsub("|","||"))
        end
    end
    return list
end

local function available(kind,target,list)
    if kind=="WHISPER" or kind=="EMOTE" then return true end
    if kind=="RAID_WARNING" then
        local leader,assistant=rawget(_G,"UnitIsGroupLeader"),rawget(_G,"UnitIsGroupAssistant")
        if not ((leader and readable(leader("player"))) or (assistant and readable(assistant("player")))) then return false end
        kind="RAID"
    end
    for _,item in ipairs(list) do
        if item.kind==kind and item.target==target then return true end
    end
    return false
end

-- A busca ignora acentos, mas a identidade de um personagem precisa preservá-los.
local function identity(name)
    local character,realm = name:match("^([^-]+)%-(.+)$")
    if not character then
        character = name
        realm = GetNormalizedRealmName and readable(GetNormalizedRealmName())
    end
    local lower = strlower or string.lower
    if type(realm) ~= "string" or realm == "" then return lower(character) end
    return lower(character).."-"..lower((realm:gsub("[%s%-]","")))
end

local function contact(m,name)
    local key = identity(name)
    for person in pairs(m.people) do
        if identity(person) == key then return person end
    end
    return name
end

local function sameTarget(a,b)
    if a.kind ~= b.kind then return false end
    if a.kind == "WHISPER" then return identity(a.target) == identity(b.target) end
    return a.target == b.target
end

local function waiting(m,entry)
    for i,pending in ipairs(m.pending) do
        if pending.text == entry.text and sameTarget(pending,entry) then return i end
    end
end

local function choose(kind,target)
    local m=model()
    local previous = m.conversation
    m.conversation = kind == "WHISPER" and target or nil
    m.channel,m.target=kind,target
    view.status:SetText("")
    if previous ~= m.conversation then
        m.bottom = true
        m.Read()
        render()
    end
    layout()
end

local function send()
    if fixture or not UI.IsShown() or (addon.SelfTestAPI and addon.SelfTestAPI.Running()) then return end
    local m=model()
    local raw=readable(view.input:GetText())
    if type(raw)~="string" then return end
    local entry,errorText=Chat.Parse(raw,m.channel,m.target,m.last)
    local function refuse(reason) view.status:SetText(reason) end
    if not entry then return refuse(errorText) end
    if not available(entry.kind,entry.target,channels()) then
        layout()
        return refuse("Este canal não está disponível.")
    end
    if entry.kind == "WHISPER" then entry.target = contact(m,entry.target) end
    choose(entry.kind,entry.target)
    if entry.text=="" then view.input:SetText(""); return end
    if waiting(m,entry) then
        return refuse("Aguardando confirmação. Confira o chat do jogo e use Esc para liberar a tentativa.")
    end
    local api=rawget(_G,"C_ChatInfo")
    local combat = InCombatLockdown and InCombatLockdown()
    if secret(combat) or combat then return refuse("Espere o fim do combate para enviar.") end
    if not api or not api.SendChatMessage or not api.InChatMessagingLockdown then
        return refuse("O envio está indisponível neste cliente.")
    end
    local ok,locked=pcall(api.InChatMessagingLockdown)
    if not ok or secret(locked) or locked~=false then return refuse("O jogo bloqueou o envio neste momento.") end
    local target=entry.target and tostring(entry.target)
    local sent,result=pcall(api.SendChatMessage,entry.text,entry.kind,nil,target)
    if not sent or secret(result) or result==false then return refuse("O jogo recusou a mensagem.") end
    entry.raw = raw
    m.pending[#m.pending+1] = entry
    view.status:SetText("Aguardando confirmação. Confira o chat do jogo e use Esc para liberar a tentativa.")
end

function UI.ReleaseFocus()
    if view then view.input:ClearFocus(); view.search:ClearFocus() end
end

local function conversation(name)
    local m=model()
    if name then
        choose("WHISPER",name)
    elseif m.channel=="WHISPER" then
        choose("SAY")
    end
end

local function cycle(list,current,delta)
    local index=0
    for i,item in ipairs(list) do if item==current then index=i end end
    return list[(index-1+delta)%#list+1]
end

local function names()
    local list={}
    for name,person in pairs(model().people) do if not person.closed then list[#list+1]=name end end
    table.sort(list)
    return list
end

local function selectPerson(delta)
    local list=names()
    if #list>0 then conversation(cycle(list,model().conversation,delta)) end
end

local function closePerson()
    local m=model()
    if m.conversation then
        if m.people[m.conversation] then m.people[m.conversation].closed=true end
        conversation(nil)
    end
end

local function controls(button)
    local f=view.frame
    view.input=CreateFrame("EditBox",nil,f)
    local input=view.input
    input:SetAutoFocus(false)
    input:SetFontObject(GameFontNormal)
    input:SetMaxLetters(Chat.LIMIT_BYTES)
    if input.SetMaxBytes then input:SetMaxBytes(Chat.LIMIT_BYTES) end
    input:SetTextInsets(6,6,0,0)
    input:SetScript("OnEscapePressed",function(self)
        local m = model()
        local raw = readable(self:GetText())
        local entry = type(raw) == "string" and Chat.Parse(raw,m.channel,m.target,m.last)
        local index = entry and waiting(m,entry)
        if index then
            table.remove(m.pending,index)
            view.status:SetText("Confirmação encerrada. Confira o chat do jogo antes de enviar novamente.")
        end
        self:ClearFocus()
    end)
    input:SetScript("OnEnterPressed",send)
    input:SetScript("OnArrowPressed",function(self,key)
        if key=="UP" or key=="DOWN" then
            self:SetText(model().history.Move(key=="UP" and -1 or 1,self:GetText()))
        end
    end)
    input:SetScript("OnTextChanged",function(self,user)
        if user then view.status:SetText("") end
    end)
    view.inputBg=K.texture(input,"BACKGROUND")
    view.inputBg:SetAllPoints()
    view.status=K.label(f)
    view.send=button("Enviar",send)
    view.selector=button("",function()
        local list=channels()
        local current
        for _,item in ipairs(list) do
            if item.kind==model().channel and item.target==model().target then current=item end
        end
        local nextItem=cycle(list,current,1)
        choose(nextItem.kind,nextItem.target)
    end)
    view.channelButtons={}
    view.people={}
    view.previous=button("<",function() selectPerson(-1) end)
    view.next=button(">",function() selectPerson(1) end)
    view.dismiss=button("×",closePerson)
    view.all=button("Todas",function() conversation(nil) end)
    view.button=button
end

local function placeControls(w,h,pad,line,font)
    local m,f=model(),view.theme
    local width=w-2*pad
    local function place(b,x,y,span)
        K.anchor(b,view.frame,x,y,span,line)
        font(b.label,"winBadge",f.ink)
        b.label:SetWidth(span-4)
        b.label:SetWordWrap(false)
        b.label:SetJustifyH("CENTER")
    end
    local list=channels()
    local label=Chat.Names[m.channel] or tostring(m.target)
    if not available(m.channel,m.target,list) then label="Indisponível" end
    local size=math.max(1,math.floor(width/(line*3.2)))
    local rows=math.ceil(#list/size)
    for i,item in ipairs(list) do
        local b=view.channelButtons[i]
        if not b then
            b=view.button("",function(self) choose(self.item.kind,self.item.target) end)
            view.channelButtons[i]=b
        end
        b.item=item
        b.label:SetText(item.label)
        place(b,pad+((i-1)%size)*width/size,h-pad-line*(2+rows-math.floor((i-1)/size)),width/size)
        local active=item.kind==m.channel and item.target==m.target
        if active then label=item.label end
        K.ink(b.label,active and f.glow or f.inkSoft)
        b:Show()
    end
    for i=#list+1,#view.channelButtons do view.channelButtons[i]:Hide() end
    if m.channel=="WHISPER" then label=displayName(m.target) end
    local y=h-pad-line
    place(view.selector,pad,y,width*.28)
    view.selector.label:SetText(label)
    local color=ChatTypeInfo and ChatTypeInfo[m.channel]
    if color then view.selector.label:SetTextColor(color.r,color.g,color.b) end
    place(view.send,pad+width*.84,y,width*.16)
    K.anchor(view.input,view.frame,pad+width*.28,y,width*.56,line)
    K.tint(view.inputBg,f.cover2)
    font(view.input,"winRowNote",f.ink)
    K.anchor(view.status,view.frame,pad,y-line,width,line)
    font(view.status,"winRowNote",f.inkSoft)
    local top=pad+line*3+4
    local people=names()
    local show=m.active==4 and #people>0
    local slots=math.min(3,#people)
    local first=1
    for i,name in ipairs(people) do if name==m.conversation then first=math.max(1,i-slots+1) end end
    for i=1,3 do
        local b=view.people[i]
        if not b then
            b=view.button("",function(self) conversation(self.person) end)
            view.people[i]=b
        end
        local name=people[first+i-1]
        b:SetShown(show and name~=nil)
        if show and name then
            b.person=name
            local unread=m.people[name].unread
            b.label:SetText(displayName(name)..(unread>0 and " "..unread or ""))
            place(b,pad+line*3+(i-1)*(width-line*5)/3,top,(width-line*5)/3)
            if name==m.conversation then K.ink(b.label,f.glow) end
        end
    end
    view.all:SetShown(show)
    view.previous:SetShown(show and #people>3)
    view.next:SetShown(show and #people>3)
    view.dismiss:SetShown(show and m.conversation~=nil and m.people[m.conversation]~=nil)
    if show then
        place(view.all,pad,top,line*2)
        place(view.previous,pad+line*2,top,line)
        place(view.next,pad+width-line*2,top,line)
        place(view.dismiss,pad+width-line,top,line)
        top=top+line
    end
    return top,h-pad-line*(rows+3)
end

layout=function()
    if not UI.IsShown() then return end
    view.appearance=options()
    local style=view.appearance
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
    local t = addon.DialogueThemes.Resolve(nil,nil,addon.DialogueThemes.Fixed({
        theme=settings.Read("theme"),themeAuto=settings.Read("themeAuto")}))

    view.theme=t
    f:SetScale(k)
    K.anchor(f,UIParent,pos.left/k,pos.top/k,w,h)
    local em = sizes.winRow
    local pad, line = em*.85, em*2
    local function font(object,role,color)
        addon.FontAPI.Apply(object,role,math.floor(sizes[role]*style.chatSize/100+.5))
        if color then K.ink(object,color) end
    end
    view.bg.Place(0,0,w,h,pad)
    view.bg.Color(t.cover1,.97,t.cover2,.99)
    view.edge.Place(0,0,w,h,pad,2)
    view.edge.Color(t.metal,.86*style.chatFrameA/100)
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
    local top,bottom=placeControls(w,h,pad,line,font)
    K.anchor(view.log,f,pad,top,w-pad*2,math.max(line,bottom-top))
    font(view.log,"winRowNote")
    K.anchor(view.logBg,f,pad,top,w-pad*2,math.max(line,bottom-top))
    K.tint(view.logBg,"000000",style.chatBgA/100)
    if view.log.SetSpacing then
        local spacing=style.chatDensity=="compact" and 0 or style.chatDensity=="wide" and view.spacing+4 or view.spacing
        view.log:SetSpacing(spacing)
    end
    if view.log.SetShadowColor then
        local shadow=view.shadow
        view.log:SetShadowColor(shadow[1],shadow[2],shadow[3],style.chatShadow and shadow[4] or 0)
    end
    font(view.empty,"winRowNote",t.inkSoft)
    K.anchor(view.author,f,pad,bottom,w*.27,line)
    font(view.author,"winRowNote",t.metalHi or t.metal)
    K.anchor(view.protected,f,pad+w*.29,bottom,w*.71-pad*2,line)
    font(view.protected,"winRowNote",t.ink)
    K.anchor(view.latest,f,w-pad-em*10,bottom,em*10,line)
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
    controls(button)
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
    view.logBg=K.texture(f,"BACKGROUND",2)
    log:SetFontObject(GameFontNormal)
    view.spacing=log.GetSpacing and readable(log:GetSpacing()) or 2
    local r,g,b,a
    if log.GetShadowColor then r,g,b,a=log:GetShadowColor() end
    view.shadow={readable(r) or 0,readable(g) or 0,readable(b) or 0,readable(a) or 1}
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
        UI.ReleaseFocus()
        model().draft=readable(view.input:GetText())
        view.input:SetText("")
        view.status:SetText("")
        search:SetText("")
        log:Clear()
        view.protected:SetText("")
        view.author:SetText("")
        updateCounts()
    end)
    f:SetScript("OnShow",function()
        model().visible=true
        view.input:SetText(model().draft or "")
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
function UI.Receive(event,text,sender,_,channelName,_,_,zone,number,baseName,_,lineID,guid)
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
        row={text=text,sender=sender,channel=channel,kind=kind,time=date("%H:%M:%S"),color=K.classColor(class)}
        player=readable(UnitName("player"))
        row.own=ownMessage(kind,sender,guid,player)
        row.censored=secret(lineID) or censored(lineID)
        if row.censored then row.sender="" end
        if not row.censored and kind=="CHANNEL" then
            local full=readable(channelName)
            if type(full)~="string" or full=="" then full=readable(baseName) end
            if type(full)=="string" and full~="" then row.fullChannel=full:gsub("|","||") end
        end
        row.battleNetToken=(kind=="BN_WHISPER" or kind=="BN_WHISPER_INFORM") and sender:match("^|Kq%d+|k$")~=nil
    end
    local changed = false
    if not row.protected and not row.censored and (kind == "WHISPER" or kind == "WHISPER_INFORM") and sender ~= "" then
        row.sender = contact(live,sender)
        if live.conversation and identity(live.conversation) == identity(row.sender) then
            changed = live.conversation ~= row.sender
            live.conversation,live.target = row.sender,row.sender
        end
    end
    local show=live.Add(index,row,player and addon.Corners.Fold(player))
    if show==nil and not live.visible then return end
    if row.own and not row.protected and not row.censored then
        local sentKind = ({WHISPER_INFORM="WHISPER",PARTY_LEADER="PARTY",RAID_LEADER="RAID",
            INSTANCE_CHAT_LEADER="INSTANCE_CHAT"})[kind] or kind
        local target
        if sentKind=="WHISPER" then target=row.sender
        elseif sentKind=="CHANNEL" then target=readable(number) end
        local match = waiting(live,{kind=sentKind,target=target,text=row.text})
        if match then
            local pending = table.remove(live.pending,match)
            live.history.Add(pending.raw)
            if not live.visible and live.draft==pending.raw then live.draft="" end
            if not fixture and UI.IsShown() then
                local raw = readable(view.input:GetText())
                local current = type(raw)=="string" and Chat.Parse(raw,live.channel,live.target,live.last)
                if current and current.text==pending.text and sameTarget(current,pending) then
                    view.input:SetText("")
                    view.status:SetText("")
                end
            end
        end
    end
    if fixture then return end
    if live.visible and index==4 and live.active==4 then layout() end
    if changed and live.visible and live.active==4 then
        render()
        show = false
    end
    if show then
        view.empty:Hide()
        append(row)
        if live.bottom or row.own then
            view.log:ScrollToBottom()
            live.bottom=true
            live.Read()
        end
    end
    if protected and live.visible and live.active==index and (index~=4 or not live.conversation) and live.query=="" and live.bottom then
        -- Falhas de exibição conservam apenas o aviso já presente no histórico.
        view.author:SetText("")
        if not pcall(view.protected.SetText,view.protected,text) then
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
    if index==10 then
        fixture.appearance={chatTs="hms",chatTagStyle="pill",chatAbbr=false,chatBrackets=true,
            chatText="white",chatBgA=75,chatDensity="wide",chatWords="expedição",chatMention=false}
    elseif index==11 then
        fixture.appearance={chatTs="off",chatClass=false,chatRealm=true,chatText="soft",
            chatFrameA=35,chatDensity="compact",chatShadow=false,chatSize=110}
    end
    for i in ipairs(Chat.Tabs) do
        local label=Chat.Tabs[i]
        local total=i==1 and 270 or 8
        for n=1,total do
            fixture.Add(i,{text="Expedição "..n.." com Aurora",sender="Ventobravo-ReinoDasMontanhas",
                channel=label:sub(1,2),kind="GUILD",color="69ccf0",time="18:42:33"},"aurora")
        end
    end
    fixture.Add(4,{protected=true})
    if index==9 then
        for _,name in ipairs({"Aurora-Reino","Aurora-Vale"}) do
            fixture.Add(4,{kind="WHISPER",sender=name,channel="De",text="Tudo pronto?",time="18:42"})
        end
    end
    fixture.Select(index==9 and 4 or index==10 and 2 or index>5 and 1 or index,"")
    UI.Toggle(true)
    if index==6 then
        view.input:SetText("Expedição ao amanhecer")
    elseif index==7 then
        choose("CHANNEL",1)
    elseif index==8 then
        view.input:SetText("Encontro na praça")
        view.status:SetText("O jogo bloqueou o envio neste momento.")
    elseif index==9 then
        conversation("Aurora-Reino")
        view.input:SetText("Até amanhã!")
    elseif index==2 then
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
    return view.frame,fixture.tabs[fixture.active],view.latest:IsShown()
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
    for _,event in ipairs({"GROUP_ROSTER_UPDATE","PLAYER_GUILD_UPDATE","CHANNEL_UI_UPDATE","CINEMATIC_START","PLAY_MOVIE"}) do
        frame:RegisterEvent(event)
    end
    frame:SetScript("OnEvent",function(_,event,...)
        if event=="PLAYER_ENTERING_WORLD" then
            if settings.Read("chatPinned") and not fixture then UI.Toggle(true) end
        elseif event=="CINEMATIC_START" or event=="PLAY_MOVIE" then UI.ReleaseFocus()
        elseif event:sub(1,9)~="CHAT_MSG_" then layout()
        else UI.Receive(event,...) end
    end)
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key=="profile" and not fixture then
                if view then view.frame:Hide() end
                live.pending,live.draft,live.conversation,live.target={},nil,nil,nil
                live.channel="SAY"
                live.history=Chat.History()
                live.Select(settings.Read("chatTab"),"")
                if settings.Read("chatPinned") then UI.Toggle(true) end
                return
            end
        end
        local redraw,relayout=false,false
        for _,key in ipairs(keys) do
            if Chat.Defaults[key]~=nil and not fixture then redraw=true end
            if key=="textSize" or key=="theme" or key=="themeAuto" or key=="pieces"
                or key=="chatPinned" or key=="interfaceScale" then relayout=true end
        end
        if redraw and UI.IsShown() then
            local offset=not live.bottom and view.log.GetScrollOffset and readable(view.log:GetScrollOffset())
            layout()
            render(true,offset)
        elseif relayout then layout() end
    end)
end

BINDING_NAME_NERDWOW_CHAT="Abrir ou fechar o chat do NerdWow"
function NerdWow_ToggleChat() return UI.Toggle() end
