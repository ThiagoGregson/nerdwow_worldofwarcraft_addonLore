local _, addon = ...
local View = {}
addon.ConversationView = View
local CIRCLE="Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local handle,root,callbacks,shown,model,speech
local top,bottom,edgeLeft,edgeRight,crest,crestShadow,name,title,zone,subzone,hint,scroll,child,line,exit
local optionScroll,optionChild,more,optionsMore
local paragraphs,paragraphData={},{}
local buttons={}
local entrance,bottomHeight,layout=0,0,nil
local preparing,faulted=false,false
local waiting=false
local measures={}
local measureOrder={}
local questPaper
local merchantPaper
local refreshPending=false
local transitioning=false
-- Barra exibida versus meta medida; troca de tamanho interpola em vez de saltar.
local M={barElapsed=0,fading=false,fadeElapsed=0,combat=false,content={},masked=false}
local function rgb(hex)
    return tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255
end
local function color(object,hex,alpha)
    local r,g,b=rgb(hex)
    object:SetTextColor(r,g,b,alpha or 1)
end
local function tint(object,hex,alpha)
    local r,g,b=rgb(hex)
    object:SetVertexColor(r,g,b,alpha or 1)
end
local function font(object,role,size)
    local _,ready=addon.FontAPI.Apply(object,role,size)
    if not ready then error("font_pending",0) end
    object:SetShadowColor(0,0,0,.9)
    object:SetShadowOffset(0,-1)
end
local function dimensions() return addon.DiagnosticAPI.Dimensions(UIParent,root) end
-- Em combate os setters de teclado são restritos: nenhum é chamado e as teclas seguem ao jogo.
function M.locked()
    local platform=addon.ConversationPlatform
    return M.combat or (platform and platform.InCombat and platform.InCombat()) or false
end
function M.keyboard(enabled)
    if M.locked() then return end
    root:EnableKeyboard(enabled); root:SetPropagateKeyboardInput(true)
end
function M.draw()
    local eased=1-(1-math.min(1,entrance/.9))^3
    top:SetHeight(math.max(.01,layout.top*eased))
    local height=bottomHeight
    if entrance<.9 then height=bottomHeight*eased; M.barFrom=nil
    elseif M.barFrom then
        local progress=math.min(1,M.barElapsed/addon.Conversation.BAR_TRANSITION)
        if progress>=1 then M.barFrom=nil
        else height=M.barFrom+(bottomHeight-M.barFrom)*(1-(1-progress)^3) end
    end
    M.barShown=math.max(.01,height)
    bottom:SetHeight(M.barShown)
end
function M.alpha(alpha) for _,object in ipairs(M.content) do object:SetAlpha(alpha) end end
function M.animate()
    if shown and M.update and not root:GetScript("OnUpdate") then root:SetScript("OnUpdate",addon.Performance.Wrap("ConversationView.OnUpdate",M.update,root)) end
end
local function safe(fn,stage)
    return function(...)
        local ok,value=addon.DiagnosticAPI.Try(fn,...)
        if not ok and callbacks then
            faulted=true
            pcall(callbacks.Error,value,stage or "view_callback",dimensions())
        end
        return ok and value
    end
end
local function texture(parent,layer)
    return parent:CreateTexture(nil,layer or "BACKGROUND")
end
local function label(parent)
    local result=parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    result:SetJustifyH("LEFT"); result:SetJustifyV("TOP")
    result:SetWordWrap(true)
    return result
end
local function button(index)
    if buttons[index] then return buttons[index] end
    local b=CreateFrame("Button",nil,optionChild)
    b:RegisterForClicks("LeftButtonUp")
    b.ring=texture(b,"ARTWORK"); b.ring:SetTexture(CIRCLE)
    b.fill=texture(b,"ARTWORK"); b.fill:SetTexture(CIRCLE)
    b.number=label(b); b.icon=texture(b,"ARTWORK"); b.symbol=label(b); b.label=label(b)
    b.light=texture(b); b.light:SetColorTexture(1,1,1,1); b.light:SetAllPoints(); b.light:SetAlpha(0)
    b:SetScript("OnEnter",safe(function()
        if b.entry and b.entry.enabled then
            color(b.label,"ffffff"); tint(b.fill,model.theme.accent); color(b.number,model.theme.night)
            b.light:SetAlpha(.055)
        end
    end))
    b:SetScript("OnLeave",safe(function()
        if model then color(b.label,b.entry.enabled and model.theme.option or model.theme.muted)
            tint(b.fill,model.theme.night); color(b.number,model.theme.accent) end
        b.light:SetAlpha(0); b:SetAlpha(1)
    end))
    b:SetScript("OnMouseDown",safe(function() if b.entry.enabled then b:SetAlpha(.65) end end))
    b:SetScript("OnMouseUp",safe(function() b:SetAlpha(1) end))
    buttons[index]=b
    return b
end
-- A medição tem uma região própria mostrada (alpha zero), nunca Hide().
local function textWidth(text,role,size,requireMetric)
    -- Never reuse a pending FontString for another font/size.
    local key=role..":"..string.format("%.9g",size)
    local meter=measures[key]
    if not meter then
        if #measureOrder>=128 then
            local oldKey=table.remove(measureOrder,1); meter=measures[oldKey]; measures[oldKey]=nil
        else
            meter=label(root); meter:SetSize(100000,1000); meter:SetPoint("TOPLEFT",root,"TOPLEFT",0,0)
            meter:SetWordWrap(false); meter:SetAlpha(0)
        end
        measures[key]=meter; measureOrder[#measureOrder+1]=key
    end
    font(meter,role,size)
    meter:SetText(text)
    local width
    if requireMetric then
        local ok,value=pcall(meter.GetUnboundedStringWidth,meter)
        if not ok or issecretvalue and issecretvalue(value) then return nil end
        width=value
    else width=meter:GetUnboundedStringWidth() end
    if type(width)=="number" and width>0 and width<math.huge then return width end
    if requireMetric then return nil end
    local _,characters=text:gsub("[^\128-\191]","")
    return characters*size*.55
end
local function textHeight(object,text,role,size,width)
    font(object,role,size)
    object:SetSpacing(layout.typography.gap)
    object:SetWidth(width); object:SetHeight(100000); object:SetText(text); object:Show()
    local height=object:GetStringHeight()
    if type(height)~="number" or height<=0 or height==math.huge then
        local lines=0
        for part in (text.."\n"):gmatch("([^\n]*)\n") do
            lines=lines+math.max(1,math.ceil(textWidth(part,role,size)/width))
        end
        height=math.max(1,lines)*size*1.45
    end
    object:SetHeight(math.max(size*1.45,height)+2*layout.scale)
    return object:GetHeight()
end
local function fit(object,text,role,size,minimum,maximum)
    while size>minimum and textWidth(text,role,size)>maximum do size=math.max(minimum,size-layout.scale) end
    if textWidth(text,role,size)>maximum then
        local ends={}
        for index=1,#text do
            local nextByte=text:byte(index+1)
            if not nextByte or nextByte<128 or nextByte>=192 then ends[#ends+1]=index end
        end
        local low,high=0,#ends
        while low<high do
            local mid=math.ceil((low+high)/2)
            if textWidth(text:sub(1,ends[mid]).."...",role,size)<=maximum then low=mid else high=mid-1 end
        end
        text=text:sub(1,ends[low] or 0).."..."
    end
    object:SetWordWrap(false); object:SetNonSpaceWrap(false)
    -- Give the client the available box, not a tight natural-width box that can
    -- acquire an automatic ellipsis after glyph metrics or pixel rounding settle.
    local used=math.min(maximum,math.max(1,math.ceil(textWidth(text,role,size)+size*.15+4*layout.scale)))
    local height=textHeight(object,text,role,size,used)
    return used,height
end
local function reveal(text)
    for index,part in ipairs(paragraphData) do
        paragraphs[index]:SetText(text:sub(part.first,math.min(#text,part.last)))
    end
end
local function scrollHint()
    local range=scroll:GetVerticalScrollRange()
    more:SetText(range>1 and (scroll:GetVerticalScroll()<range-1 and addon.Text.cinemaMore or addon.Text.cinemaPrevious) or "")
    range=optionScroll:GetVerticalScrollRange()
    optionsMore:SetText(range>1 and (optionScroll:GetVerticalScroll()<range-1
        and addon.Text.cinemaOptionsMore or addon.Text.cinemaOptionsPrevious) or "")
end
local function keyHint()
    if model and speech then
        local text=addon.Conversation.Hint(model,not speech.IsComplete(),M.locked())
        if hint:GetText()~=text then hint:SetText(text) end
    end
end
local function place()
    if not shown or not model then return end
    local viewport=dimensions()
    local width,height=viewport.viewportWidth,viewport.viewportHeight
    local paperKind=model.kind=="quest" or model.kind=="merchant"
    local t=addon.FontAPI.Scale(model.textSize)
    -- Comércio com a bolsa desligada: o pergaminho termina antes das bolsas da Blizzard abertas e se
    -- refaz quando elas abrem, fecham ou se reposicionam.
    local bagsLeft
    if model.kind=="merchant" and model.nativeBags then
        M.watchBags()
        local bounds=addon.NativeBags.Bounds()
        bagsLeft=bounds and bounds.left
    end
    -- Pergaminho e comércio recebem a camada de peças do perfil (lugar, escala e opacidade).
    local function layoutFor(line)
        if model.kind=="merchant" then
            return addon.MerchantPresentation.Layout(width,height,line,t,model.nativeBags,bagsLeft,model.pieces)
        end
        if paperKind then return addon.QuestPresentation.Layout(width,height,line,t,model.pieces) end
        return addon.Conversation.Layout(width,height,line,t)
    end
    layout=layoutFor(nil)
    if not layout then return false end
    local s=layout.scale
    layout=layoutFor(textWidth(addon.Conversation.LINE_SAMPLE,"speech",t.speech))
    local u=t.unit
    local widthText,left=layout.textWidth,layout.textLeft
    local titleText=model.npc and model.npc.title or ""
    local titleSpace=titleText~="" and math.min(widthText*.36,
        math.ceil(textWidth(titleText,"caption",t.caption)+t.caption*.15+4*s)+14*u) or 0
    name:ClearAllPoints(); name:SetPoint("TOPLEFT",root,"BOTTOMLEFT",left,layout.bottom-18*s)
    local nameWidth,nameHeight=fit(name,model.npc and model.npc.name or addon.Text.cinemaUnknownNPC,
        "name",layout.nameSize,t.minimum,widthText-titleSpace)
    color(name,model.theme.glow)
    title:ClearAllPoints(); title:SetPoint("TOPLEFT",name,"TOPRIGHT",14*u,-3*s)
    local _,titleHeight=fit(title,titleText,"caption",t.caption,t.minimum,math.max(1,widthText-nameWidth-14*u))
    color(title,model.theme.muted)
    local header=math.max(nameHeight,titleText~="" and titleHeight+3*s or 0)
    zone:ClearAllPoints(); zone:SetPoint("TOP",root,"TOP",0,-6*s)
    -- Na conversa o local usa o tamanho de abertura; no comércio a dica de atalhos divide a faixa
    -- superior com ele, e o local volta ao tamanho de seção para não encostar nela.
    local zoneRole=layout.hintLeft and "heading" or "opening"
    local zoneWidth=fit(zone,model.location and model.location.zone or addon.Text.cinemaUnknownLocation,
        zoneRole,layout.hintLeft and t.heading or layout.zoneSize,t.minimum,width*.4)
    color(zone,model.theme.glow,.85); zone:SetJustifyH("CENTER")
    subzone:ClearAllPoints(); subzone:SetPoint("TOP",zone,"BOTTOM",0,-1*s)
    local subzoneText=model.location and model.location.subZone or ""
    local subzoneWidth=fit(subzone,subzoneText,"note",t.note,t.minimum,width*.3)
    color(subzone,model.theme.muted); subzone:SetJustifyH("CENTER")
    local zoneGroup=zoneWidth+(subzoneText~="" and subzoneWidth+12*s or 0)
    -- Com a bolsa desligada, as faixas vêm do layout do comércio e deixam a direita para as bolsas do jogo.
    local barWidth = layout.barWidth or width
    top:ClearAllPoints(); top:SetPoint("TOPLEFT", root); top:SetWidth(barWidth)
    bottom:ClearAllPoints(); bottom:SetPoint("BOTTOMLEFT", root); bottom:SetWidth(barWidth)
    zone:ClearAllPoints(); zone:SetPoint("TOPLEFT",root,"TOPLEFT",(barWidth-zoneGroup)/2,-6*s)
    subzone:ClearAllPoints(); subzone:SetPoint("TOPLEFT",zone,"TOPRIGHT",12*s,-3*s)
    -- Comércio: atalhos no canto superior esquerdo, longe do pergaminho.
    local hintPoint,hintX=layout.hintLeft and "TOPLEFT" or "TOPRIGHT",layout.hintLeft and 48*s or -48*s
    hint:ClearAllPoints(); hint:SetPoint(hintPoint,root,hintPoint,hintX,-layout.top+17*s)
    -- A dica fica na faixa superior: só o pergaminho que invade essa faixa limita a largura dela.
    local hintLimit=layout.dock and layout.dock.top<layout.top and layout.dock.left or width
    local hintWidth=layout.hintLeft and math.max(1,math.min(hintLimit,barWidth)-96*s) or width*.65
    local _,hintHeight=fit(hint,addon.Conversation.Hint(model,not speech.IsComplete(),M.locked()),"note",t.note,t.minimum,hintWidth)
    hint:ClearAllPoints(); hint:SetPoint(hintPoint,root,hintPoint,hintX,-layout.top+hintHeight+4*s)
    color(hint,model.theme.muted,.8)
    font(exit.label,"heading",t.heading); color(exit.label,model.theme.muted)
    exit:SetSize(28*s,28*s); exit:ClearAllPoints(); exit:SetPoint("TOPRIGHT",root,"TOPLEFT",barWidth-14*s,-6*s)
    exit.label:SetWordWrap(false)
    scroll:SetWidth(widthText); child:SetWidth(widthText)
    optionScroll:SetWidth(widthText); optionChild:SetWidth(widthText)
    paragraphData=addon.Conversation.Paragraphs(model.text)
    local speechHeight=0
    for index,part in ipairs(paragraphData) do
        local object=paragraphs[index]
        if not object then object=label(child); paragraphs[index]=object end
        object:SetWordWrap(true); object:SetNonSpaceWrap(true); object:SetSpacing(t.gap)
        object:ClearAllPoints(); object:SetPoint("TOPLEFT",child,"TOPLEFT",0,-speechHeight)
        color(object,model.theme.subtitle)
        speechHeight=speechHeight+textHeight(object,part.text,"speech",layout.speechSize,widthText)
        if index<#paragraphData then speechHeight=speechHeight+layout.speechSize*.32 end
    end
    for index=#paragraphData+1,#paragraphs do paragraphs[index]:Hide() end
    child:SetHeight(math.max(1,speechHeight))
    local x,y,rowHeight=0,0,0
    local entries=paperKind and {} or model.entries
    for index,entry in ipairs(entries) do
        local b=button(index); b.entry=entry; b:Show()
        local tokenCallbacks=callbacks
        b:SetScript("OnClick",safe(function() tokenCallbacks.Choose(index) end))
        local text=entry.text and entry.text:find("%S") and entry.text or addon.Text.cinemaUnknownOption
        local numberSize=t.number
        local diameter=numberSize*1.6
        local labelLeft=diameter+28*u
        local itemWidth=math.min(widthText,math.max(110*s,textWidth(text,"body",layout.optionSize)+labelLeft+12*s))
        if x>0 and x+itemWidth>widthText then x=0; y=y-rowHeight-7*s; rowHeight=0 end
        b:ClearAllPoints(); b:SetPoint("TOPLEFT",optionChild,"TOPLEFT",x,y)
        b.label:ClearAllPoints(); b.label:SetPoint("TOPLEFT",b,"TOPLEFT",labelLeft,-3*s)
        b.label:SetWordWrap(true); b.label:SetNonSpaceWrap(true)
        color(b.label,entry.enabled and model.theme.option or model.theme.muted,entry.enabled and 1 or .6)
        local itemHeight=math.max(diameter+8*s,textHeight(b.label,text,"body",layout.optionSize,itemWidth-labelLeft-6*s)+8*s)
        b:SetSize(itemWidth,itemHeight)
        for _,circle in ipairs({b.ring,b.fill}) do circle:ClearAllPoints(); circle:SetPoint("TOPLEFT",b,"TOPLEFT",0,-4*s) end
        b.ring:SetSize(diameter,diameter); tint(b.ring,model.theme.accent,.75)
        b.fill:SetSize(diameter-2*s,diameter-2*s); b.fill:ClearAllPoints(); b.fill:SetPoint("CENTER",b.ring,"CENTER",0,0)
        tint(b.fill,model.theme.night)
        font(b.number,"number",numberSize); color(b.number,model.theme.accent)
        b.number:SetWordWrap(false); b.number:SetText(tostring(index)); b.number:SetJustifyH("CENTER"); b.number:SetJustifyV("MIDDLE")
        b.number:ClearAllPoints(); b.number:SetPoint("CENTER",b.ring,"CENTER",0,0); b.number:SetSize(diameter,diameter)
        b.icon:ClearAllPoints(); b.icon:SetPoint("TOPLEFT",b,"TOPLEFT",diameter+8*u,-6*u); b.icon:SetSize(16*u,16*u)
        b.symbol:ClearAllPoints(); b.symbol:SetPoint("TOPLEFT",b,"TOPLEFT",diameter+8*u,-4*u); b.symbol:SetSize(20*u,t.heading*1.5)
        font(b.symbol,"heading",t.heading); b.symbol:SetWordWrap(false)
        color(b.symbol,entry.kind=="active" and model.theme.muted or model.theme.secondary)
        if entry.kind=="conversation" and entry.icon then
            b.icon:SetTexture(entry.icon); b.icon:Show(); b.symbol:Hide()
        else
            b.icon:Hide(); b.symbol:Show()
            b.symbol:SetText(entry.kind=="available" and "!" or entry.kind=="conversation" and "·" or "?")
        end
        b:SetEnabled(entry.enabled); b:SetAlpha(1); b.light:SetAlpha(0)
        rowHeight=math.max(rowHeight,itemHeight); x=x+itemWidth+18*s
    end
    for index=#entries+1,#buttons do buttons[index]:Hide() end
    local optionHeight=#entries>0 and -y+rowHeight+2*s or 0
    optionChild:SetHeight(math.max(1,optionHeight))
    local boxes=addon.Conversation.Arrange(layout,header,speechHeight,optionHeight)
    bottomHeight=boxes.bottom
    if entrance>=.9 and M.barShown and math.abs(M.barShown-bottomHeight)>.5 then
        M.barFrom,M.barElapsed=M.barShown,0; M.animate()
    end
    name:ClearAllPoints(); name:SetPoint("TOPLEFT",root,"BOTTOMLEFT",left,boxes.headerTop)
    scroll:ClearAllPoints(); scroll:SetPoint("TOPLEFT",root,"BOTTOMLEFT",left,boxes.speechTop)
    scroll:SetHeight(boxes.speechHeight)
    optionScroll:ClearAllPoints(); optionScroll:SetPoint("BOTTOMLEFT",root,"BOTTOMLEFT",left,boxes.optionBottom)
    optionScroll:SetHeight(boxes.optionHeight)
    more:ClearAllPoints(); more:SetPoint("TOPLEFT",root,"BOTTOMLEFT",left,boxes.speechBottom-2*s)
    font(more,"note",t.note); color(more,model.theme.muted,.8)
    more:SetSize(widthText,t.note*1.6); more:SetWordWrap(false)
    optionsMore:ClearAllPoints(); optionsMore:SetPoint("BOTTOMLEFT",root,"BOTTOMLEFT",left,18*s)
    font(optionsMore,"note",t.note); color(optionsMore,model.theme.muted,.8)
    optionsMore:SetSize(widthText,t.note*1.6); optionsMore:SetWordWrap(false)
    scroll:UpdateScrollChildRect(); optionScroll:UpdateScrollChildRect()
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(),scroll:GetVerticalScrollRange()))
    optionScroll:SetVerticalScroll(math.min(optionScroll:GetVerticalScroll(),optionScroll:GetVerticalScrollRange()))
    scrollHint()
    -- Opacidade das peças: só o fundo das faixas; nome, fala e opções continuam inteiros.
    local r,g,b=rgb(model.theme.night)
    local barAlpha=addon.Conversation.BarAlpha(model)
    top:SetColorTexture(r,g,b,barAlpha); bottom:SetColorTexture(r,g,b,barAlpha)
    local ar,ag,ab=rgb(model.theme.accent)
    edgeLeft:SetGradient("HORIZONTAL",CreateColor(ar,ag,ab,0),CreateColor(ar,ag,ab,.6))
    edgeRight:SetGradient("HORIZONTAL",CreateColor(ar,ag,ab,.6),CreateColor(ar,ag,ab,0))
    -- As linhas de brilho medem metade da faixa inferior, não da tela: ficam dentro dela.
    for _,edge in ipairs({edgeLeft,edgeRight}) do edge:SetSize(barWidth/2,1) end
    addon.ThemeArt.Apply({crest,crestShadow},model.theme)
    -- Só o brasão redondo recebe a máscara circular; os demais aparecem inteiros, sem recorte.
    local round=model.theme.roundCrest==true
    if round~=M.masked then
        for _,object in ipairs({crest,crestShadow}) do
            if round then object:AddMaskTexture(M.mask) else object:RemoveMaskTexture(M.mask) end
        end
        M.masked=round
    end
    crest:SetSize(56*u,56*u); crestShadow:SetSize(58*u,58*u)
    crest:ClearAllPoints(); crest:SetPoint("TOPLEFT",root,"BOTTOMLEFT",left-84*u,boxes.headerTop)
    crestShadow:ClearAllPoints(); crestShadow:SetPoint("CENTER",crest,"CENTER",0,-2*s)
    crestShadow:SetVertexColor(0,0,0,.65); crest:SetVertexColor(1,1,1,1)
    if model.kind=="quest" then questPaper.Place(model,layout) end
    if model.kind=="merchant" then merchantPaper.Place(model,layout) end
    reveal(speech.GetText())
    M.draw()
    return true
end
local function arrange()
    local ok,value=addon.DiagnosticAPI.Try(place)
    -- A partially prepared layout must never reveal the full typewriter text.
    if speech then reveal(speech.GetText()) end
    if ok then return value end
    if value.message=="font_pending" then return false,"font_pending" end
    addon.DiagnosticAPI.Raise(value,"interface_error")
end
function M.watchBags()
    if M.bagsWatched then return end
    M.bagsWatched=true
    addon.NativeBags.Watch(safe(function()
        if shown and model and model.kind=="merchant" and model.nativeBags then arrange() end
    end,"native_bags"))
end
local function paperAnimating()
    return questPaper and model and model.kind=="quest" and questPaper.IsAnimating() or false
end
function M.step(_,delta)
    if questPaper and model.kind=="quest" then questPaper.Advance(delta) end
    if entrance<.9 then
        entrance=math.min(.9,entrance+delta)
        M.draw()
        if not M.fading then M.alpha(1-(1-entrance/.9)^3) end
    elseif M.barFrom then
        M.barElapsed=M.barElapsed+delta; M.draw()
    end
    if M.fading then
        M.fadeElapsed=M.fadeElapsed+delta
        local alpha=math.min(1,M.fadeElapsed/addon.Conversation.BAR_TRANSITION)
        M.alpha(alpha); M.fading=alpha<1
    end
    local text,changed=speech.Advance(delta)
    if changed then reveal(text); keyHint() end
    if entrance==.9 and speech.IsComplete() and not paperAnimating() and not M.barFrom and not M.fading then
        root:SetScript("OnUpdate",nil)
    end
end
function View.New(newCallbacks)
    callbacks=newCallbacks
    if handle then return handle end
    root=CreateFrame("Frame",nil,UIParent); root:Hide(); root:SetAllPoints(UIParent)
    M.update=safe(M.step,"OnUpdate")
    addon.FontAPI.Watch(safe(function()
        if preparing then return end
        if waiting then waiting=false; if callbacks.Ready then callbacks.Ready() end
        elseif shown and model then
            local ready,code=arrange()
            if ready==false and code~="font_pending" then error("layout_unavailable") end
            if ready and refreshPending then refreshPending=false; if callbacks.Updated then callbacks.Updated() end end
        end
    end,"font_ready"))
    root:SetFrameStrata("DIALOG"); root:EnableMouse(false)
    if not M.locked() then root:EnableKeyboard(false); root:SetPropagateKeyboardInput(true) end
    top,bottom=texture(root),texture(root)
    top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT")
    bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT")
    edgeLeft,edgeRight=texture(root,"BORDER"),texture(root,"BORDER")
    edgeLeft:SetColorTexture(1,1,1,1); edgeRight:SetColorTexture(1,1,1,1)
    edgeLeft:SetPoint("TOPLEFT",bottom,"TOPLEFT",0,1); edgeRight:SetPoint("TOPRIGHT",bottom,"TOPRIGHT",0,1)
    crestShadow,crest=texture(root,"ARTWORK"),texture(root,"OVERLAY")
    M.mask=root:CreateMaskTexture(nil,"ARTWORK"); M.mask:SetTexture(CIRCLE); M.mask:SetAllPoints(crest)
    name,title,zone,subzone,hint=label(root),label(root),label(root),label(root),label(root)
    scroll=CreateFrame("ScrollFrame",nil,root); child=CreateFrame("Frame",nil,scroll)
    scroll:SetScrollChild(child); scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",safe(function(_,delta)
        scroll:SetVerticalScroll(math.max(0,math.min(scroll:GetVerticalScrollRange(),scroll:GetVerticalScroll()-delta*42*layout.scale)))
        scrollHint()
    end))
    line=label(child); paragraphs[1]=line
    optionScroll=CreateFrame("ScrollFrame",nil,root); optionChild=CreateFrame("Frame",nil,optionScroll)
    optionScroll:SetScrollChild(optionChild); optionScroll:EnableMouseWheel(true)
    optionScroll:SetScript("OnMouseWheel",safe(function(_,delta)
        optionScroll:SetVerticalScroll(math.max(0,math.min(optionScroll:GetVerticalScrollRange(),optionScroll:GetVerticalScroll()-delta*42*layout.scale)))
        scrollHint()
    end))
    more,optionsMore=label(root),label(root)
    exit=CreateFrame("Button",nil,root); exit.label=label(exit); exit.label:SetAllPoints(); exit.label:SetJustifyH("CENTER")
    exit.label:SetText("×"); exit:SetScript("OnClick",safe(function() callbacks.Close() end))
    exit:SetScript("OnEnter",safe(function() color(exit.label,"ffffff") end))
    exit:SetScript("OnLeave",safe(function() if model then color(exit.label,model.theme.muted) end end))
    M.content={name,title,zone,subzone,hint,crest,crestShadow,scroll,optionScroll,more,optionsMore,exit}
    root:SetScript("OnKeyDown",safe(function(_,key)
        -- Já propagando desde o início do combate: Esc fecha o painel nativo pelo jogo.
        if M.locked() then return end
        root:SetPropagateKeyboardInput(true)
        if (shown or transitioning) and addon.ConversationPlatform.KeyAllowed(true) and callbacks.Key(key) then root:SetPropagateKeyboardInput(false) end
    end))
    root:SetScript("OnKeyUp",safe(function() if not M.locked() then root:SetPropagateKeyboardInput(true) end end))
    root:SetScript("OnSizeChanged",safe(function()
        if not preparing and shown then
            local ready,code=arrange()
            if ready==false and code~="font_pending" then error("layout_unavailable") end
        end
    end,"OnSizeChanged"))
    root:SetScript("OnShow",safe(function()
        if shown and model and not preparing then
            local ready,code=arrange()
            if ready==false and code~="font_pending" then error("layout_unavailable") end
            M.keyboard(true)
            if entrance<.9 or not speech.IsComplete() or paperAnimating() or M.barFrom or M.fading then root:SetScript("OnUpdate",addon.Performance.Wrap("ConversationView.OnUpdate2",M.update,root)) end
        end
    end,"OnShow"))
    root:SetScript("OnHide",safe(function()
        root:SetScript("OnUpdate",nil); M.keyboard(false)
        if addon.SelfTestAPI then addon.SelfTestAPI.InterfaceClosed() end
    end,"OnHide"))
    handle={}
    function handle.Transition()
        shown=false; waiting=false; refreshPending=false; transitioning=true
        root:SetScript("OnUpdate",nil)
        if questPaper then questPaper.Hide() end
        if merchantPaper then merchantPaper.Hide() end
        scroll:Hide(); optionScroll:Hide()
        for _,object in ipairs({name,title,zone,subzone,hint,crest,crestShadow,more,optionsMore,exit}) do object:SetAlpha(0) end
        local viewport=dimensions()
        local initial=addon.Conversation.Layout(viewport.viewportWidth,viewport.viewportHeight)
        if not initial then root:Hide(); return end
        layout=layout or initial
        if bottomHeight<=0 then bottomHeight=initial.bottom end
        local r,g,b=rgb(model and model.theme.night or "07060a")
        top:ClearAllPoints(); top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT")
        bottom:ClearAllPoints(); bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT")
        top:SetColorTexture(r,g,b,1); bottom:SetColorTexture(r,g,b,1)
        local function bars(_,delta)
            entrance=math.min(.9,entrance+(delta or 0))
            if entrance==.9 and M.barFrom then M.barElapsed=M.barElapsed+(delta or 0) end
            M.draw()
            if entrance==.9 and not M.barFrom then root:SetScript("OnUpdate",nil) end
        end
        bars(nil,0)
        root:SetAlpha(1); root:Show(); M.keyboard(true)
        if entrance<.9 then root:SetScript("OnUpdate",addon.Performance.Wrap("ConversationView.OnUpdate3",safe(bars,"transition"),root)) end
    end
    function handle.Show(input,retryFonts)
        local retained=transitioning
        transitioning=false
        faulted=false; preparing=false; waiting=false; refreshPending=false
        if retryFonts~=false then addon.FontAPI.Retry() end
        model=input; speech=assert(addon.Conversation.NewSpeech(input.text,input.speechSpeed))
        if not retained then entrance=0 end
        if input.kind=="quest" then
            if not questPaper then
                questPaper=addon.QuestView.New(root,{Font=font,Width=textWidth,Height=textHeight,Safe=safe,
                    Callbacks=function() return callbacks end})
            end
            questPaper.Start()
        elseif questPaper then questPaper.Hide() end
        if input.kind=="merchant" then
            if not merchantPaper then
                merchantPaper=addon.MerchantView.New(root,{Font=font,Width=textWidth,Height=textHeight,Safe=safe,
                    Callbacks=function() return callbacks end,HintChanged=function() keyHint() end})
            end
        elseif merchantPaper then merchantPaper.Hide() end
        -- Comércio usa a mesma camada das conversas: a bolsa própria substitui as bolsas da Blizzard (Bolsa.md).
        root:SetFrameStrata("DIALOG")
        local viewport=dimensions()
        local initial=addon.Conversation.Layout(viewport.viewportWidth,viewport.viewportHeight)
        if not initial then
            handle.Transition(); return false,"layout_pending",viewport
        end
        initial=addon.Conversation.Layout(viewport.viewportWidth,viewport.viewportHeight,nil,addon.FontAPI.Scale(input.textSize))
        local s=initial.scale
        if input.kind=="quest" then questPaper.Prepare(initial.typography) end
        -- Start the sizes needed by this layout together, so a missing asset has
        -- one verification window instead of a separate wait for every label.
        for _,role in ipairs(addon.FontAPI.Roles()) do
            addon.FontAPI.Prepare(role,initial.typography.body)
        end
        shown=true; preparing=true
        root:SetAlpha(0); root:Show(); scroll:Show(); optionScroll:Show(); preparing=false
        if faulted or not shown then return false,"view_failed",dimensions() end
        local ready,code=arrange()
        if not ready then
            handle.Transition()
            waiting=code=="font_pending"
            return false,code or "layout_pending",dimensions()
        end
        scroll:SetVerticalScroll(0)
        optionScroll:SetVerticalScroll(0); scrollHint()
        if not retained then top:SetHeight(.01); bottom:SetHeight(.01); M.barShown=.01 end
        -- Troca de momento: o texto novo acompanha a barra em vez de surgir fora dela.
        M.fading,M.fadeElapsed=retained and entrance>=.9,0
        M.alpha(M.fading and 0 or 1-(1-math.min(1,entrance/.9))^3)
        if faulted or not shown then return false,"view_failed",dimensions() end
        M.keyboard(true); root:SetAlpha(1)
        root:SetScript("OnUpdate",addon.Performance.Wrap("ConversationView.OnUpdate4",M.update,root))
        return true,nil,dimensions()
    end
    function handle.Hide()
        shown=false; transitioning=false; entrance=0; bottomHeight=0; layout=nil
        M.barShown,M.barFrom,M.fading=nil,nil,false
        preparing=false; waiting=false; refreshPending=false; root:SetScript("OnUpdate",nil); M.keyboard(false)
        root:Hide(); model,speech=nil,nil; M.combat=false
        if questPaper then questPaper.Hide() end
        if merchantPaper then merchantPaper.Hide() end
        root:SetFrameStrata("DIALOG")
    end
    function handle.Complete() if speech then reveal(speech.Complete()); keyHint() end end
    function handle.IsTyping() return speech and not speech.IsComplete() or false end
    function handle.Selection(value)
        if questPaper then questPaper.Selection(value); keyHint() end
    end
    function handle.Fallback()
        if not waiting and not refreshPending then return false end
        addon.FontAPI.UseFallback("conversation_preparation_deadline")
        return true
    end
    function handle.Configure(preferences)
        if not model or not shown then return end
        addon.Conversation.Configure(model,preferences)
        if speech then speech.SetSpeed(model.speechSpeed) end
        local ready,code=arrange()
        if ready==false and code~="font_pending" then error("layout_unavailable") end
    end
    function handle.Recorded(kind,payload)
        if model and model.kind=="merchant" then if merchantPaper then merchantPaper.Recorded(kind,payload) end
        elseif questPaper then questPaper.Recorded(kind) end
    end
    -- Esc fecha primeiro o painel de quantidade (ou a busca) do comércio; Enter confirma a compra.
    function handle.Escape()
        if model and model.kind=="merchant" and merchantPaper then return merchantPaper.Escape() end
        return false
    end
    function handle.Confirm()
        if model and model.kind=="merchant" and merchantPaper and merchantPaper.IsPanelOpen() then return merchantPaper.Confirm() end
        return false
    end
    function handle.Refresh(input)
        if not shown or not model or (input.kind~="quest" and input.kind~="merchant") or model.kind~=input.kind then error("invalid_interaction") end
        if input.text~=model.text then speech=assert(addon.Conversation.NewSpeech(input.text,input.speechSpeed)) end
        model=input
        local ready,code=arrange()
        refreshPending=ready==false and code=="font_pending"
        if ready==false and code~="font_pending" then error("layout_unavailable") end
        if (not speech.IsComplete() or entrance<.9 or paperAnimating() or M.barFrom or M.fading) and not root:GetScript("OnUpdate") then
            root:SetScript("OnUpdate",addon.Performance.Wrap("ConversationView.OnUpdate5",M.update,root))
        end
        return ready,code
    end
    -- Chamado no PLAYER_REGEN_DISABLED, antes do bloqueio: última troca de propagação permitida.
    function handle.Combat(active)
        if active==true and not M.combat and root and not M.locked() then
            root:SetPropagateKeyboardInput(true)
        end
        M.combat=active==true
        if shown then
            keyHint()
            if model and model.kind == "merchant" then place() end
        end
    end
    return handle
end
-- Contrato de inspeção, somente leitura, usado pelo autoteste (/nerdwow autoteste): frames
-- próprios da cena, o tema aplicado e se ela já terminou de abrir. Não altera estado nem callbacks.
function View.Surface()
    if not root then return nil end
    local paper
    if model and model.kind=="quest" and questPaper then paper=questPaper.Surface()
    elseif model and model.kind=="merchant" and merchantPaper then paper=merchantPaper.Surface() end
    return {root=root,paper=paper,shown=shown==true,kind=model and model.kind or nil,
        theme=model and model.theme and model.theme.key or nil,
        settled=shown==true and not preparing and not waiting and not refreshPending and entrance>=.9
            and speech~=nil and speech.IsComplete() and not paperAnimating() and not M.barFrom and not M.fading}
end
