local _, addon = ...
local Chat, W, K = addon.Chat, addon.Window, addon.Window.Kit
local System, SystemView = addon.ChatSystem, addon.ChatSystemView
local UI = { ROOT="NerdWowChat" }
addon.ChatUI = UI
local id, live = "chatWindow", Chat.New()
local settings, profiles, fixture, view
-- Lugar padrão: 1,4 unidade do mockup da esquerda (como a Tela 1) e a base a 22% da altura, acima do bloco central de
-- duas linhas. Uma unidade do mockup é 1% da largura, no máximo 1,7778% da altura.
local LEFT,BASE=1.4,.22
local function left(w,h) return LEFT*math.min(w/100,1.7778*h/100) end
local function bounds(w,h,sizes)
    local width, height = math.min(w*.94, sizes.winRow*49), math.min(h*.65, sizes.winRow*34)
    return {left=left(w,h), top=h-height-h*BASE, width=width, height=height}
end
-- A altura mínima acompanha o tamanho do texto do chat: cerca de cinco mensagens à vista em qualquer tamanho.
local function textScale()
    local appearance=fixture and fixture.appearance
    if fixture then return (appearance and appearance.chatSize or 100)/100 end
    return (settings and settings.Read("chatSize") or 100)/100
end
local function least(w,h,sizes)
    local b=bounds(w,h,sizes)
    return {width=b.width*.76, height=math.max(b.height*.58,sizes.winRow*18.5*textScale())}
end
addon.Pieces.Register({id=id,title="Chat",chapter="corners",anchor="BOTTOMLEFT",bounds=bounds,
    resizable=true,minSize=least})
-- Lugar salvo antes da 0.86.0, medido a partir do padrão antigo (2,5% da largura e base a 16%): a janela arrastada fica
-- exatamente onde estava. Quem nunca arrastou não tem x nem y e recebe o padrão novo.
function UI.Converted(entry,w,h)
    if not entry or not entry.x and not entry.y then return entry end
    local result={}
    for key,value in pairs(entry) do result[key]=value end
    result.x=(entry.x or 0)+(w*.025-left(w,h))/(h/100)
    result.y=(entry.y or 0)+16-100*BASE
    return result
end
local function settle()
    if settings.Read("chatPlaced") or type(UIParent)~="table" or not UIParent.GetWidth then return end
    local w,h=UIParent:GetWidth(),UIParent:GetHeight()
    if not w or not h or w<=0 or h<=0 then return end
    local layout=profiles.Pieces()
    local before=layout[id]
    -- O campo é marcado antes: gravar a posição avisa quem assina "pieces" e volta a passar por aqui.
    settings.Set("chatPlaced",true)
    if before and (before.x or before.y) then
        layout[id]=UI.Converted(before,w,h)
        profiles.SetPieces(layout)
    end
end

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

-- Aviso de envio. Na aba Sistema ele divide a linha com o texto protegido.
local function say(text)
    view.status:SetText(text)
    if text~="" and model().active==System.TAB then view.protected:SetText("") end
end

-- Abas com a largura do próprio texto: uma linha quando as seis cabem, senão duas de três, sem encolher a letra.
-- Devolve true quando o número de linhas mudou e a janela precisa se refazer.
local function placeTabs(force)
    local m,place=model(),view.tabPlace
    local changed=force
    for i,button in ipairs(view.tabs) do
        local count=m.tabs[i].unread
        local shown=i==System.TAB and count>99 and "99+" or count
        local text=Chat.Tabs[i]..(count>0 and " "..shown or "")
        if button.text~=text then
            changed=changed or #(button.text or "")~=#text
            button.text=text
            button.label:SetText(text)
        end
        K.ink(button.label,i==m.active and view.theme.glow or view.theme.ink)
        button.line:SetShown(i==m.active)
    end
    if not changed or not place then return end
    local widths={}
    for i,button in ipairs(view.tabs) do widths[i]=button.label:GetUnboundedStringWidth() end
    local spots,rows=System.Tabs(widths,place.width,place.em)
    if not force and rows~=view.tabRows then return true end
    view.tabRows=rows
    for i,button in ipairs(view.tabs) do
        K.anchor(button,view.frame,place.x+spots[i].x,place.y+spots[i].y*place.line,spots[i].w,place.line)
    end
end

local layout
local function updateCounts()
    if addon.CornersUI then addon.CornersUI.ChatCount() end
    if not UI.IsShown() then return end
    local m = model()
    if placeTabs() then return layout() end
    if m.active==System.TAB and SystemView.Count(view,m.system) then return layout() end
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

-- Lista em uso: a própria na aba Sistema, a do jogo nas outras.
local function board() return model().active==System.TAB and view.list or view.log end

-- Lista da aba Sistema. Quem está lendo mensagens antigas continua na mesma linha, também quando um grupo muda.
local function appendSystem(entry)
    local text,r,g,b,head=SystemView.Text(entry,view.appearance,view.theme,model().query,view.logWidth)
    view.list:Add({text=text,r=r,g=g,b=b,head=head,nested=entry.nested})
    view.keys[#view.keys+1]=entry.key
end
local function keyIndex(key)
    local at=1
    for i,each in ipairs(view.keys) do if each<=key then at=i end end
    return at
end
-- group: grupo que acabou de abrir ou fechar; a linha dele fica onde está, com os primeiros itens à vista.
local function renderSystem(preserve,group)
    local m,log=model(),view.list
    local offset,key=0,nil
    if not m.bottom then
        offset=log:GetScrollOffset()
        key=view.keys and view.keys[#view.keys-offset]
    end
    local below=group and #view.keys-offset-keyIndex(group)
    log:Clear()
    if not preserve then
        view.protected:SetText("")
        view.author:SetText("")
    end
    view.keys={}
    local entries,found=m.system.Lines(m.query)
    for _,entry in ipairs(entries) do appendSystem(entry) end
    m.system.dropped=0
    view.empty:SetText(m.system.Empty(m.query))
    view.empty:SetShown(found==0)
    view.results:SetText(m.query=="" and "" or found==1 and "1 resultado" or found.." resultados")
    log:ScrollToBottom()
    if key then
        local at=below and keyIndex(group)+below+(m.system.open[group] and 3 or 0) or keyIndex(key)
        log:SetScrollOffset(math.max(0,#view.keys-at))
    end
    updateCounts()
end
-- Uma rajada redesenha a lista no máximo quatro vezes por segundo.
local function renderSoon()
    if view.queued then return end
    view.queued=true
    addon.Performance.Timer("Chat.Timer.redraw",C_Timer.After,.25,function()
        view.queued=false
        if UI.IsShown() and model().active==System.TAB then renderSystem(true) end
    end)
end

local function render(preserve,offset)
    local m = model()
    if m.active==System.TAB then return renderSystem(preserve) end
    view.log:Clear()
    view.log:SetMaxLines(Chat.LIMIT)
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

local function selectTab(index,query)
    if index~=System.TAB then SystemView.Hide(view) end
    model().Select(index,query)
    if not fixture then settings.Set("chatTab",index) end
    if view.input then layout() end
    render()
end

local function onScroll()
    local m = model()
    m.bottom = board():AtBottom()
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
        if Chat.SameText(pending.text,entry.text) and sameTarget(pending,entry) then return i end
    end
end

local function choose(kind,target)
    local m=model()
    local previous = m.conversation
    m.conversation = kind == "WHISPER" and target or nil
    m.channel,m.target=kind,target
    say("")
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
    local function refuse(reason) say(reason) end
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
    say("Aguardando confirmação. Confira o chat do jogo e use Esc para liberar a tentativa.")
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
            say("Confirmação encerrada. Confira o chat do jogo antes de enviar novamente.")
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
        if user then say("") end
    end)
    view.Focusable(input)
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

local function placeControls(w,h,pad,line,font,low)
    local m,f=model(),view.theme
    local width=w-2*pad
    local function place(b,x,y,span)
        K.anchor(b,view.frame,x,y,span,line)
        font(b.label,"winBadge",f.ink)
        b.label:SetWidth(span-4)
        b.label:SetWordWrap(false)
        b.label:SetJustifyH("CENTER")
    end
    local system=m.active==System.TAB
    local list=channels()
    local label=Chat.Names[m.channel] or tostring(m.target)
    if not available(m.channel,m.target,list) then label="Indisponível" end
    local size=math.max(1,math.floor(width/(line*3.2)))
    -- Na aba Sistema com a janela baixa, a barra de canais sai: o canal continua no botão ao lado do campo.
    local hidden=system and low
    local rows=hidden and 0 or math.ceil(#list/size)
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
        b:SetShown(not hidden)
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
    local top=pad+line*(2+view.tabRows)+4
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
    -- Na aba Sistema, o texto protegido divide a linha com o aviso de envio.
    return top,h-pad-line*(rows+(system and 2 or 3))
end

layout=function()
    if not UI.IsShown() then return end
    view.appearance=options()
    local style=view.appearance
    local sizes = addon.FontAPI.Scale(settings.Read("textSize"))
    local screenW,screenH = UIParent:GetWidth(), UIParent:GetHeight()
    local pos = addon.Pieces.Place(id,screenW,screenH,sizes,fixture and (fixture.pieces or {}) or W.Effective(profiles.Pieces()),
        {scale=settings.Read("interfaceScale"),alpha=settings.Read("pieceAlpha")})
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
    local system=model().active==System.TAB
    local low=h<24*em*style.chatSize/100
    K.anchor(view.head,f,pad,pad,w-pad*2-line*3,line)
    font(view.title,"winRow",t.metalHi or t.metal)
    K.anchor(view.pin,f,w-pad-line*3,pad,line*2,line)
    K.anchor(view.close,f,w-pad-line,pad,line,line)
    font(view.pin.label,"winRow",settings.Read("chatPinned") and t.glow or t.inkSoft)
    font(view.close.label,"winRow",t.ink)
    for _,b in ipairs(view.tabs) do
        font(b.label,"winBadge",t.ink)
        K.tint(b.line,t.glow)
    end
    view.tabPlace={x=pad,y=pad+line,width=w-pad*2,line=line,em=em*style.chatSize/100}
    placeTabs(true)
    K.anchor(view.search,f,pad,pad+line*(1+view.tabRows),w-pad*2,line)
    font(view.search,"winRowNote",t.ink)
    font(view.hint,"winRowNote",t.inkSoft)
    K.tint(view.searchBg,t.cover2)
    local top,bottom=placeControls(w,h,pad,line,font,low)
    view.logWidth=w-pad*2
    if system then
        font(view.results,"winRowNote",t.inkSoft)
        local used,chosen=SystemView.Place(view,model().system,{x=pad,y=top,width=w-pad*2,right=w-pad-line*3-em*.4,head=pad,
            text=sizes.winRowNote*style.chatSize/100},low,em,font,t)
        top=top+used
        -- O botão do filtro fica no cabeçalho, fora da área de arrasto.
        if low then K.anchor(view.head,f,pad,pad,w-pad*2-line*3-chosen-em*.8,line) end
    end
    K.anchor(view.log,f,pad,top,w-pad*2,math.max(line,bottom-top))
    font(view.log,"winRowNote")
    K.anchor(view.list,f,pad,top,w-pad*2,math.max(line,bottom-top))
    view.log:SetShown(not system)
    view.list:SetShown(system)
    K.anchor(view.logBg,f,pad,top,w-pad*2,math.max(line,bottom-top))
    K.tint(view.logBg,"000000",style.chatBgA/100)
    local spacing=style.chatDensity=="compact" and 0 or style.chatDensity=="wide" and view.spacing+4 or view.spacing
    local shadow=view.shadow
    local function finish(object)
        if object.SetSpacing then object:SetSpacing(spacing) end
        if object.SetShadowColor then
            object:SetShadowColor(shadow[1],shadow[2],shadow[3],style.chatShadow and shadow[4] or 0)
        end
    end
    finish(view.log)
    view.list.Style(function(text) font(text,"winRowNote"); finish(text) end,sizes.winRowNote*style.chatSize/100,spacing,
        SystemView.Sample(style))
    font(view.empty,"winRowNote",t.inkSoft)
    K.anchor(view.author,f,pad,bottom,w*.27,line)
    font(view.author,"winRowNote",t.metalHi or t.metal)
    K.anchor(view.protected,f,pad+w*.29,bottom,w*.71-pad*2,line)
    font(view.protected,"winRowNote",t.ink)
    if system then
        -- Sobre a lista, no centro, como no mockup.
        K.anchor(view.latest,f,w/2-em*4.5,bottom-line*.95,em*9,line*.8)
        view.latestBg.Place(0,0,em*9,line*.8,line*.4)
        view.latestBg.Color(t.secondary,1)
        font(view.latest.label,"winRowNote","160d00")
    else
        K.anchor(view.latest,f,w-pad-em*10,bottom,em*10,line)
        font(view.latest.label,"winBadge",t.glow)
    end
    view.latestBg.SetShown(system)
    view.window.PlaceGrips(w,h)
    updateCounts()
end

local function build()
    local f = CreateFrame("Frame",UI.ROOT,UIParent)
    f:Hide()
    f:SetFrameStrata("HIGH")
    f:EnableMouse(true)
    view={frame=f,tabs={},window={id=id,parent=f,frame=f,resizable=true,settings=settings}}
    view.bg=K.roundRect(f,"BACKGROUND",0,1)
    view.edge=K.ringRect(f,"BORDER",0,"ring9_1")
    view.head=CreateFrame("Frame",nil,f)
    view.title=K.label(view.head)
    view.title:SetPoint("LEFT")
    view.title:SetText("Chat")
    W.Handle(view.window,view.head,UIParent,id)
    -- Parado, o chat fica abaixo das outras janelas. Clicar, rolar, arrastar, abrir ou pôr o cursor num campo o traz para
    -- a frente; clicar fora ou abrir outra janela o devolve. Mensagem nova não passa por aqui.
    W.Resting(f,function() return view.input:HasFocus() or view.search:HasFocus() end)
    function view.Focusable(edit)
        edit:SetScript("OnEditFocusGained",function() W.Front(f) end)
        edit:SetScript("OnEditFocusLost",function() W.Settle(f) end)
    end
    W.RaiseOnClick(f,f)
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
    view.Focusable(search)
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
    view.list=SystemView.List(f)
    local function wheel(s,delta)
        W.Front(f)
        if delta>0 then s:ScrollUp() else s:ScrollDown() end
        onScroll()
    end
    local function click(s,link,text,key)
        if secret(link) or secret(text) or secret(key) or key~="LeftButton" then return end
        local group=SystemView.GroupLink(link)
        if group then
            local m=model()
            m.system.Toggle(group)
            -- A linha do grupo fica parada: o que abre aparece abaixo dela.
            m.bottom=false
            renderSystem(true,group)
            onScroll()
            return
        end
        local kind=link:match("^([%a]+):")
        if kind~="item" and kind~="spell" and kind~="quest" and kind~="achievement" and kind~="currency" then return end
        if IsShiftKeyDown() then
            local m=model()
            UI.Insert(m.active==System.TAB and System.Original(m.system.rows,link)
                or text:find("|H",1,true) and text or "|H"..link.."|h"..text.."|h")
        elseif not IsControlKeyDown() and not IsAltKeyDown() then
            SetItemRef(link,text,key,s)
        end
    end
    for _,list in ipairs({log,view.list}) do
        list:EnableMouse(true)
        list:EnableMouseWheel(true)
        list:SetScript("OnMouseWheel",wheel)
        list:SetScript("OnHyperlinkClick",click)
    end
    view.author=K.label(f)
    view.author:SetWordWrap(false)
    view.protected=K.label(f)
    view.protected:SetWordWrap(false)
    view.empty=K.label(f)
    view.empty:SetPoint("CENTER")
    view.latest=button("",function() board():ScrollToBottom(); onScroll() end)
    SystemView.Build(view,button,function(kind)
        local m=model()
        m.system.kind=kind
        m.bottom=true
        view.picking=false
        m.Read()
        layout()
        renderSystem()
    end)
    f:SetScript("OnHide",function()
        model().Close()
        UI.ReleaseFocus()
        SystemView.Hide(view)
        model().draft=readable(view.input:GetText())
        view.input:SetText("")
        say("")
        search:SetText("")
        log:Clear()
        view.list:Clear()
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

-- automatic: abertura sem o jogador (alfinete na entrada do jogo, troca de perfil e volta da amostra). Abre embaixo.
function UI.Toggle(force,automatic)
    if force==nil then force=not UI.IsShown() end
    if not force then
        if view then view.frame:Hide() end
        if not fixture and settings then settings.Set("chatPinned",false) end
        return true
    end
    if not settings or not profiles or not UIParent then return false end
    if not view then build() end
    view.frame:Show()
    if automatic then W.Rest(view.frame) else W.Front(view.frame) end
    return true
end

-- Vínculo no campo do NerdWow, só com o cursor nele. O chat do jogo continua a tratar o resto.
function UI.Insert(link)
    if fixture or not UI.IsShown() or secret(link) or type(link)~="string" or not view.input:HasFocus() then return false end
    local raw=readable(view.input:GetText())
    if type(raw)~="string" then return false end
    local cursor=view.input.GetCursorPosition and readable(view.input:GetCursorPosition()) or #raw
    local piece=System.Insertion(raw,cursor,link,Chat.LIMIT_BYTES)
    if not piece then say("O vínculo não cabe na mensagem."); return false end
    view.input:Insert(piece)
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

-- Os números das abas e do filtro mudam no máximo uma vez por quadro, também numa rajada.
local function countSoon()
    if view.counting then return end
    view.counting=true
    addon.Performance.Timer("Chat.Timer.count",C_Timer.After,0,function() view.counting=false; updateCounts() end)
end
-- Aba Sistema. Texto protegido vira uma linha com o tipo e a hora, sem conteúdo.
local function receiveSystem(kind,text,sender)
    local row={type=kind,time=date("%H:%M:%S")}
    local named=kind=="conquista"
    if secret(text) or named and secret(sender) then row.protected=true
    else
        if type(text)~="string" or text=="" then return end
        if named and type(sender)=="string" and sender~="" then
            local short=rawget(_G,"Ambiguate")
            local ok,name=pcall(short or error,sender,"none")
            text=System.Named(text,ok and type(readable(name))=="string" and name or sender)
        end
        row.text=text
    end
    local draw=live.AddSystem(row)
    if fixture or not live.visible then return end
    if draw=="linha" then
        view.empty:Hide()
        appendSystem({kind="linha",key=row.id,row=row})
        if live.query~="" then renderSoon() end
    elseif draw then renderSoon() end
    if row.protected and live.active==System.TAB and live.bottom and live.query==""
        and (live.system.kind=="todos" or live.system.kind==kind) and (view.status:GetText() or "")=="" then
        if not pcall(view.protected.SetText,view.protected,text) then view.protected:SetText("") end
    end
    countSoon()
end

-- Só o FontString recebe o valor secreto. A memória guarda um marcador sem conteúdo.
function UI.Receive(event,text,sender,_,channelName,_,_,zone,number,baseName,_,lineID,guid)
    local index,channel,kind=Chat.Route(event,readable(zone),readable(number))
    if not index then return end
    if index==System.TAB then
        if kind=="SYSTEM" and not secret(text) and type(text)=="string" then SystemView.Saw(text) end
        return receiveSystem(channel,text,sender)
    end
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
                if current and Chat.SameText(current.text,pending.text) and sameTarget(current,pending) then
                    view.input:SetText("")
                    say("")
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

-- Mensagens fictícias da aba Sistema: os oito tipos, um grupo de saques, a marca Novas e uma linha protegida.
local function link(color,name) return "|cff"..color.."|Hitem:0|h["..name.."]|h|r" end
UI.SystemSample={{"sistema","Bem-vindo a Dornogal."},{"experiencia","Você ganha 4.120 pontos de experiência."}}
for i=1,12 do
    local names={"Minério de Bismuto","Flor-de-luz","Pano Tecido","Couro Resistente"}
    UI.SystemSample[#UI.SystemSample+1]={"saque","Você recebe saque: "..link("1eff00",names[(i-1)%4+1]).."."}
end
for _,entry in ipairs({{"dinheiro","Você saqueia 2 de ouro, 14 de prata e 50 de cobre."},
    {"moeda","Você recebe moeda: "..link("0070dd","Cristais Ressonantes").." x45."},
    {"pericia","Sua perícia em Herborismo subiu para 62."},{"sistema"},
    {"conquista","[Nahla] conquistou o feito [Explorador da Ilha de Dorn]!"},
    {"saque","Você recebe saque: "..link("0070dd","Pedra de Afiar Robusta").." x3."},
    {"addon","Aljava: 3 rotas atualizadas."}}) do UI.SystemSample[#UI.SystemSample+1]=entry end

-- A cena usa outro modelo. O coletor continua recebendo eventos reais em live.
local reopen
function UI.UseFixture(index)
    if not index then
        if not fixture then return end
        UI.Toggle(false)
        fixture=nil
        updateCounts()
        if reopen then UI.Toggle(true,true) end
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
    for i=1,System.TAB-1 do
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
    if index>11 then
        -- 12: aba Sistema no tamanho padrão. 13: a menor janela com o maior texto do chat.
        for _,entry in ipairs(UI.SystemSample) do
            fixture.AddSystem({type=entry[1],text=entry[2],protected=not entry[2],time="18:42:33"})
        end
        fixture.system.unread=4
        if index==13 then
            fixture.appearance={chatSize=160}
            fixture.pieces={[id]={w=1,h=1}}
        end
    end
    fixture.Select(index>11 and System.TAB or index==9 and 4 or index==10 and 2 or index>5 and 1 or index,"")
    UI.Toggle(true)
    if index==6 then
        view.input:SetText("Expedição ao amanhecer")
    elseif index==7 then
        choose("CHANNEL",1)
    elseif index==8 then
        view.input:SetText("Encontro na praça")
        say("O jogo bloqueou o envio neste momento.")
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
    return view.frame,fixture.tabs[fixture.active],view.latest:IsShown(),view.list
end

function UI.Initialize(handle,profile)
    settings,profiles=handle,profile
    if UIParent and profiles then settle() end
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
            if settings.Read("chatPinned") and not fixture and not UI.IsShown() then UI.Toggle(true,true) end
        elseif event=="CINEMATIC_START" or event=="PLAY_MOVIE" then UI.ReleaseFocus()
        elseif event:sub(1,9)~="CHAT_MSG_" then layout()
        else UI.Receive(event,...) end
    end)
    SystemView.Copy(receiveSystem)
    -- Shift + clique em item das bolsas: o jogo chama ChatFrameUtil.InsertLink, e o campo do NerdWow recebe o mesmo
    -- vínculo quando está em foco. O gancho posterior não muda o retorno nem a caixa do jogo.
    local hook,chat=rawget(_G,"hooksecurefunc"),rawget(_G,"ChatFrameUtil")
    if hook and type(chat)=="table" and chat.InsertLink then
        hook(chat,"InsertLink",addon.Performance.Wrap("Chat.hook.InsertLink",function(link) UI.Insert(link) end))
    end
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do if key=="profile" then settle() end end
        for _,key in ipairs(keys) do
            if key=="profile" and not fixture then
                if view then view.frame:Hide() end
                live.pending,live.draft,live.conversation,live.target={},nil,nil,nil
                live.channel="SAY"
                live.history=Chat.History()
                live.Select(settings.Read("chatTab"),"")
                if settings.Read("chatPinned") then UI.Toggle(true,true) end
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
