local _,addon=...
-- Desenho da aba Sistema e entrada das mensagens que só passam pela janela padrão do jogo (Dev/Chat.md). A lista, a
-- memória e a janela são de Integration/Chat.lua; este arquivo não guarda mensagem.
local System,K=addon.ChatSystem,addon.Window.Kit
local M={}
addon.ChatSystemView=M
local MARK="ffd06b"
local LINES=System.LIMIT+System.LIMIT/System.GROUP+System.STALE+10
M.LINES=math.floor(LINES)

local function secret(value) return issecretvalue and issecretvalue(value) end

local function icon(id)
    local entry=System.ByID[id]
    local r,g,b=K.rgb(entry.tint)
    return string.format("|T%s:0:0:0:0:64:64:0:64:0:64:%d:%d:%d|t",addon.BookArt["sys_"..id].path,
        math.floor(r*255+.5),math.floor(g*255+.5),math.floor(b*255+.5))
end
local icons={}
function M.Clock(style,time) return style.chatTs=="hms" and time or time:sub(1,5) end

-- Lista da aba Sistema. A lista do jogo desenha cada mensagem num texto só, e a continuação cairia embaixo da hora. Aqui
-- a hora e o ícone ficam numa coluna e a mensagem em outra, com a largura que sobra. Os métodos têm o nome e o sentido
-- dos da lista do jogo: a rolagem anda uma mensagem por vez, e quem está lendo acima do fim continua na mesma linha.
function M.List(parent)
    local list=CreateFrame("Frame",nil,parent)
    list:SetClipsChildren(true)
    list:SetHyperlinksEnabled(true)
    list.items,list.offset,list.column,list.spacing,list.size={},0,0,0,12
    local rows,style={},nil
    local function label()
        local text=K.label(list,"ARTWORK")
        if style then style(text) end
        return text
    end
    -- Some no alfa e não com Hide: o jogo mede texto escondido como zero.
    local ruler=label()
    ruler:SetPoint("TOPLEFT")
    ruler:SetWordWrap(false)
    ruler:SetAlpha(0)
    function list.Draw()
        list.dirty=false
        list:SetScript("OnUpdate",nil)
        local width,height=list:GetWidth(),list:GetHeight()
        ruler:SetText(list.sample or "")
        list.column=math.ceil(ruler:GetUnboundedStringWidth()+list.size*.5)
        local y,used=0,0
        for index=#list.items-list.offset,1,-1 do
            if y>=height then break end
            used=used+1
            local row=rows[used]
            if not row then
                row={body=label(),head=label()}
                row.head:SetWordWrap(false)
                rows[used]=row
            end
            local item=list.items[index]
            local left=item.head and list.column+(item.nested and list.size*2 or 0) or 0
            row.body:Show()
            row.body:ClearAllPoints()
            row.body:SetPoint("BOTTOMLEFT",list,"BOTTOMLEFT",left,y)
            row.body:SetWidth(math.max(1,width-left))
            row.body:SetText(item.text)
            row.body:SetTextColor(item.r,item.g,item.b)
            row.head:SetShown(item.head~=nil)
            row.head:SetText(item.head or "")
            row.head:ClearAllPoints()
            row.head:SetPoint("TOPLEFT",row.body,"TOPLEFT",-list.column,0)
            y=y+row.body:GetStringHeight()+list.spacing
        end
        for index=used+1,#rows do
            rows[index].body:SetText("")
            rows[index].head:SetText("")
            rows[index].body:Hide()
            rows[index].head:Hide()
        end
    end
    -- Autoteste: mensagens à vista, quantas passam de uma linha e se alguma hora invade a coluna do texto.
    function list.Measure()
        local shown,long,clear=0,0,true
        for _,row in ipairs(rows) do
            if row.body:IsShown() then
                shown=shown+1
                if row.body:GetStringHeight()>list.size*2.2 then long=long+1 end
                if row.head:IsShown() and row.head:GetUnboundedStringWidth()>list.column then clear=false end
            end
        end
        return shown,long,clear
    end
    -- Muitas mudanças no mesmo quadro viram um desenho só. Parada, a lista não roda nada.
    local draw=addon.Performance.Wrap("Chat.System.OnUpdate",list.Draw)
    local function mark()
        if list.dirty then return end
        list.dirty=true
        list:SetScript("OnUpdate",draw)
    end
    -- apply(texto): fonte e sombra de cada linha. sample: hora e ícone de exemplo, que dão a largura da coluna.
    function list.Style(apply,size,spacing,sample)
        style,list.size,list.spacing,list.sample=apply,size,spacing,sample
        apply(ruler)
        for _,row in ipairs(rows) do apply(row.body); apply(row.head) end
        mark()
    end
    function list:Add(item)
        self.items[#self.items+1]=item
        if #self.items>M.LINES then table.remove(self.items,1) end
        if self.offset>0 then self:SetScrollOffset(self.offset+1) end
        mark()
    end
    function list:Clear() self.items,self.offset={},0; mark() end
    function list:GetScrollOffset() return self.offset end
    function list:SetScrollOffset(value) self.offset=math.max(0,math.min(value,#self.items-1)); mark() end
    function list:ScrollUp() self:SetScrollOffset(self.offset+1) end
    function list:ScrollDown() self:SetScrollOffset(self.offset-1) end
    function list:ScrollToBottom() self:SetScrollOffset(0) end
    function list:AtBottom() return self.offset==0 end
    return list
end
-- Hora e ícone de exemplo. Os números da fonte têm todos a mesma largura, e os ícones também.
function M.Sample(style)
    icons.sistema=icons.sistema or icon("sistema")
    return (style.chatTs=="off" and "" or M.Clock(style,"00:00:00").." ")..icons.sistema
end

-- Uma entrada de System.Lines vira uma linha da lista. Devolve o texto, a cor e a parte da esquerda (hora e ícone), que
-- falta na marca Novas.
function M.Text(entry,style,theme,query,width)
    if entry.kind=="novas" then
        local hex=K.mix(theme.secondary,.45,"ffffff")
        local r,g,b=K.rgb(hex)
        local side=math.max(8,math.floor((width-(theme.newsWidth or 50))/2-14))
        local rule=string.format("|TInterface\\Buttons\\WHITE8X8:1:%d:0:0:8:8:0:8:0:8:%d:%d:%d|t",side,
            math.floor(r*255*.7),math.floor(g*255*.7),math.floor(b*255*.7))
        return rule.."  Novas  "..rule,r,g,b
    end
    local row=entry.row
    local id=row and row.type or "saque"
    local clock=""
    local time=row and row.time or entry.time
    if style.chatTs~="off" and time then
        clock="|cffb5acbf"..M.Clock(style,time).."|r "
    end
    icons[id]=icons[id] or icon(id)
    local head=clock..icons[id]
    if row and row.protected then
        local r,g,b=K.rgb("ffcc66")
        return System.PROTECTED,r,g,b,head
    end
    local r,g,b=K.rgb(System.ByID[id].color)
    if style.chatText=="white" then r,g,b=1,1,1
    elseif style.chatText=="soft" then r,g,b=r*.65+.35,g*.65+.35,b*.65+.35 end
    if entry.kind=="grupo" then
        return entry.total.." saques: "..System.Lighten(entry.names).." |cffffffff|Haddon:NerdWow:grupo:"..entry.id.."|h["
            ..(entry.open and "Recolher" or "e mais "..entry.total-2).."]|h|r",r,g,b,head
    end
    return System.Mark(System.Lighten(row.text),query,MARK),r,g,b,head
end
function M.GroupLink(link) return tonumber(link:match("^addon:NerdWow:grupo:(%d+)$")) end

-- Filtro por tipo: botões acima da lista. Na janela baixa viram um só botão no cabeçalho, que abre o painel por cima.
function M.Build(view,button,pick)
    local box=CreateFrame("Frame",nil,view.frame)
    view.filter=box
    box.bg=K.roundRect(box,"BACKGROUND",0,1)
    box:Hide()
    local function chip(id,parent)
        local b=button("",function(self) pick(self.kind) end)
        b:SetParent(parent)
        b.kind=id
        b.bg=K.roundRect(b,"BACKGROUND",0,1)
        b.edge=K.ringRect(b,"BORDER",0,"ring9_1")
        b.icon=K.texture(b,"ARTWORK")
        -- Sem ponto, o jogo mede a largura do texto como zero.
        b.label:ClearAllPoints()
        b.label:SetPoint("LEFT")
        b.label:SetWordWrap(false)
        b:SetScript("OnEnter",function(self) self.hover=true; M.Paint(self,view.theme) end)
        b:SetScript("OnLeave",function(self) self.hover=false; M.Paint(self,view.theme) end)
        return b
    end
    view.kinds={chip("todos",box)}
    for _,entry in ipairs(System.Types) do view.kinds[#view.kinds+1]=chip(entry.id,box) end
    view.chosen=chip("todos",view.frame)
    view.chosen:SetScript("OnClick",function()
        view.picking=not view.picking
        box:SetShown(view.picking)
    end)
    view.chosen.tip=K.texture(view.chosen,"ARTWORK",0,"arrowDown")
    view.chosen:Hide()
    view.results=K.label(view.search)
    view.results:SetPoint("RIGHT",-8,0)
    view.results:SetJustifyH("RIGHT")
    view.latestBg=K.roundRect(view.latest,"BACKGROUND",0,1)
end
function M.Paint(b,theme)
    local entry=System.ByID[b.kind]
    local hex=entry and entry.tint or theme.glow
    b.bg.Color(b.active and hex or "ffffff",b.active and .26 or b.hover and .1 or .045)
    b.edge.Color(b.active and K.mix(hex,.85,"ffffff") or "ffffff",b.active and .9 or .14)
    K.ink(b.label,(b.active or b.hover) and "ffffff" or theme.inkSoft)
    b.icon:SetShown(entry~=nil)
    if entry then
        b.icon:SetTexture(addon.BookArt["sys_"..entry.id].path)
        K.tint(b.icon,entry.tint)
    end
end
local function size(b,x,y,w,h,mark,theme)
    K.anchor(b,b:GetParent(),x,y,w,h)
    b.bg.Place(0,0,w,h,h/2)
    b.edge.Place(0,0,w,h,h/2,h/18)
    local left=h*.34
    if b.kind~="todos" then
        K.anchor(b.icon,b,left,(h-mark)/2,mark,mark)
        left=left+mark*1.3
    end
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT",left,0)
    M.Paint(b,theme)
end
local function label(id,count) return (id=="todos" and "Todos" or System.ByID[id].name).." "..count end
local function count(system,id) return id=="todos" and #system.rows or system.counts[id] end
local function wide(b,h,mark)
    return math.ceil(b.label:GetUnboundedStringWidth()+h*.8+(b.kind~="todos" and mark*1.3 or 0))
end

-- Textos dos botões. Devolve true quando algum mudou de comprimento, e aí a janela precisa refazer as linhas.
function M.Count(view,system)
    local changed=false
    for _,b in ipairs(view.kinds) do
        local text=label(b.kind,count(system,b.kind))
        if b.text~=text then
            changed=changed or not b.text or #b.text~=#text
            b.text=text
            b.label:SetText(text)
        end
    end
    local text=label(system.kind,count(system,system.kind))
    if view.chosen.text~=text then
        changed=changed or #(view.chosen.text or "")~=#text
        view.chosen.text=text
        view.chosen.label:SetText(text)
    end
    return changed
end

-- rect: área da lista. Devolve a altura que o filtro ocupa acima dela (0 na janela baixa).
function M.Place(view,system,rect,low,em,font,theme)
    M.Count(view,system)
    -- O jogo só mede texto à vista: os botões aparecem antes da medida.
    if not low then view.picking=false end
    view.filter:Show()
    view.chosen:SetShown(low)
    local textSize=rect.text
    local h=math.max(em*1.5,textSize*1.5)
    local mark=textSize*1.15
    local widths={}
    for i,b in ipairs(view.kinds) do
        b.active=b.kind==system.kind
        font(b.label,"winRowNote")
        widths[i]=wide(b,h,mark)
    end
    local gap,inset=em*.3,low and em*.5 or 0
    local spots,used=System.Flow(widths,rect.width-2*inset,h,gap)
    for i,b in ipairs(view.kinds) do size(b,inset+spots[i].x,inset+spots[i].y,spots[i].w,h,mark,theme) end
    local box=view.filter
    local height=used+2*inset
    K.anchor(box,view.frame,rect.x,rect.y,rect.width,height)
    box:SetFrameLevel(view.log:GetFrameLevel()+(low and 10 or 2))
    box.bg.Place(0,0,rect.width,height,em*.5)
    box.bg.Color("17111f",low and 1 or 0)
    box:EnableMouse(low)
    box:SetShown(not low or view.picking==true)
    if low then
        view.chosen.kind=system.kind
        view.chosen.active=true
        font(view.chosen.label,"winRowNote")
        local w=wide(view.chosen,h,mark)+mark*.9
        size(view.chosen,rect.right-w,rect.head+(em*2-h)/2,w,h,mark,theme)
        K.anchor(view.chosen.tip,view.chosen,w-h*.4-mark*.5,(h-mark*.5)/2,mark*.5,mark*.5)
        K.tint(view.chosen.tip,"ffffff")
        return 0,w
    end
    return used+em*.4,0
end
function M.Hide(view)
    view.picking=false
    view.filter:Hide()
    view.chosen:Hide()
    view.results:SetText("")
end

-- Avisos de outros addons. O gancho posterior em AddMessage roda depois da janela padrão, lê os argumentos e não grava
-- nada nela: a chamada do jogo já terminou. Texto protegido é descartado sem comparação.
local seen,total,stamp,waiting={},0,nil,{}
function M.Saw(text)
    local now=GetTime()
    -- Só o que chegou neste quadro ainda pode ser comparado. A memória se limpa no quadro seguinte a um lote.
    if now~=stamp and total>=System.STALE then seen,total={},0 end
    stamp=now
    if seen[text]==nil then total=total+1 end
    seen[text]=now
end
function M.Copy(receive)
    local hook=rawget(_G,"hooksecurefunc")
    local frame=rawget(_G,"DEFAULT_CHAT_FRAME") or rawget(_G,"ChatFrame1")
    if not hook or type(frame)~="table" or type(frame.AddMessage)~="function" then return false end
    local kinds,known={},false
    local function learn()
        for kind,info in pairs(ChatTypeInfo or {}) do
            if type(info)=="table" and info.id then kinds[info.id]=kind; known=true end
        end
    end
    local function settle()
        local list=waiting
        waiting={}
        for _,entry in ipairs(list) do
            if seen[entry.text]~=entry.at then receive("sistema",entry.text) end
        end
    end
    hook(frame,"AddMessage",addon.Performance.Wrap("Chat.hook.AddMessage",function(_,text,_,_,_,typeID,_,_,event)
        if secret(text) or secret(typeID) or secret(event) then return end
        if type(text)~="string" or text=="" then return end
        if not known then learn() end
        local kind=System.Copied(typeID,event,kinds)
        if kind=="addon" then receive("addon",text)
        elseif kind=="espera" then
            -- O evento CHAT_MSG_SYSTEM do mesmo texto pode chegar antes ou depois, no mesmo quadro.
            waiting[#waiting+1]={text=text,at=GetTime()}
            if #waiting==1 then addon.Performance.Timer("Chat.Timer.system",C_Timer.After,0,settle) end
        end
    end))
    return true
end
