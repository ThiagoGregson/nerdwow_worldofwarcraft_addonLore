local _, addon = ...
local View = {}
addon.QuestView = View
-- Provisional skin: replace these slots when the original 2.4 artwork is ready.
local ART={paperAtlas="QuestBG-Parchment",circle="Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
    unknownItem="Interface\\Icons\\INV_Misc_QuestionMark",book="Interface\\Icons\\INV_Misc_Book_09",
    coins={"Interface\\MoneyFrame\\UI-GoldIcon","Interface\\MoneyFrame\\UI-SilverIcon","Interface\\MoneyFrame\\UI-CopperIcon"}}
local function prepare(typography)
    for _,role in ipairs(addon.FontAPI.Roles()) do addon.FontAPI.Prepare(role,typography.body) end
end
function View.Preload(width,height)
    local layout=addon.QuestPresentation.Layout(width,height)
    if layout then prepare(addon.FontAPI.Scale()) end
end
local function rgb(hex)
    return tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255
end
local function texture(parent,layer) return parent:CreateTexture(nil,layer or "BACKGROUND") end
local function solid(parent,hex,alpha,layer)
    local t=texture(parent,layer); local r,g,b=rgb(hex); t:SetColorTexture(r,g,b,alpha or 1); return t
end
local function circle(parent,hex,alpha)
    local t=texture(parent,"ARTWORK"); t:SetTexture(ART.circle)
    local r,g,b=rgb(hex); t:SetVertexColor(r,g,b,alpha or 1); return t
end
local function gradient(parent,orientation,from,to)
    local t=solid(parent,"ffffff")
    t:SetGradient(orientation,CreateColor(unpack(from)),CreateColor(unpack(to)))
    return t
end
function View.New(parent,options)
    local q,labels,items,actions,markers,coins={},{},{},{},{},{}
    local model,layout,elapsed,selected,active=nil,nil,0,nil,false
    local contentHeight,t=1,nil
    local ink=addon.DialogueThemes.Resolve()
    local labelIndex,itemIndex=0,0
    local root=CreateFrame("Frame",nil,parent); root:Hide(); root:EnableMouse(false)
    local clip=CreateFrame("ScrollFrame",nil,root)
    local paper=CreateFrame("Frame",nil,clip); clip:SetScrollChild(paper)
    local ornaments=CreateFrame("Frame",nil,root); ornaments:SetAllPoints(root)
    ornaments:SetFrameLevel(paper:GetFrameLevel()+5); ornaments:EnableMouse(false)
    local base=solid(paper,ink.paper); base:SetAllPoints()
    local grain=texture(paper)
    if type(C_Texture)=="table" and type(C_Texture.GetAtlasInfo)=="function"
        and C_Texture.GetAtlasInfo(ART.paperAtlas) then
        grain:SetAtlas(ART.paperAtlas); grain:SetAllPoints(); grain:SetAlpha(.48)
    end
    local shadeLeft=gradient(paper,"HORIZONTAL",{.34,.20,.08,.48},{.34,.20,.08,0})
    local shadeRight=gradient(paper,"HORIZONTAL",{.34,.20,.08,0},{.34,.20,.08,.48})
    local shadeTop=gradient(paper,"VERTICAL",{.32,.19,.07,0},{.32,.19,.07,.28})
    local shadeBottom=gradient(paper,"VERTICAL",{.32,.19,.07,.28},{.32,.19,.07,0})
    local scroll=CreateFrame("ScrollFrame",nil,paper); scroll:EnableMouseWheel(true); scroll:EnableMouse(true)
    -- O rolador fica dentro do papel que desenrola (outro ScrollFrame): o recorte é pedido explicitamente.
    if type(scroll.SetClipsChildren)=="function" then scroll:SetClipsChildren(true) end
    local child=CreateFrame("Frame",nil,scroll); scroll:SetScrollChild(child)
    local footer=CreateFrame("Frame",nil,paper)
    -- Faixa própria da dica "Role para ler mais", entre o rolador e o rodapé; ambos acima do conteúdo.
    local band=CreateFrame("Frame",nil,paper); band:EnableMouse(false)
    footer:SetFrameLevel(scroll:GetFrameLevel()+3); band:SetFrameLevel(scroll:GetFrameLevel()+3)
    local bandHeight,hintHeight=24,16
    local footerTint=solid(footer,ink.paperFooter,.93); footerTint:SetAllPoints()
    local footerRule=solid(footer,ink.paperRule,.25); footerRule:SetPoint("TOPLEFT"); footerRule:SetPoint("TOPRIGHT")
    local function font(object,role,size,hex,alpha)
        options.Font(object,role,size)
        object:SetShadowOffset(0,0)
        local r,g,b=rgb(hex or ink.paperInk); object:SetTextColor(r,g,b,alpha or 1)
    end
    local function makeLabel(parentFrame)
        local object=parentFrame:CreateFontString(nil,"OVERLAY","GameFontNormal")
        object:SetJustifyH("LEFT"); object:SetJustifyV("TOP")
        object:SetWordWrap(true); object:SetNonSpaceWrap(true)
        return object
    end
    local note=makeLabel(footer)
    local more=makeLabel(band)
    local book=texture(footer,"ARTWORK"); book:SetTexture(ART.book)
    local ruleLeft,ruleRight=solid(child,ink.paperLine,.6),solid(child,ink.paperLine,.6)
    local diamond=solid(child,ink.paperLine,.7,"ARTWORK"); diamond:SetRotation(math.pi/4)
    local sealOuter=circle(ornaments,ink.sealDark)
    local sealInner=circle(ornaments,ink.seal)
    local sealRim=circle(ornaments,ink.sealRim,.28)
    local sealCenter=circle(ornaments,ink.seal)
    local sealCrest=texture(ornaments,"OVERLAY")
    local rods={}
    for index=1,2 do
        local rod=CreateFrame("Frame",nil,ornaments)
        rod.wood=solid(rod,"ffffff"); rod.wood:SetAllPoints()
        rod.highlight=solid(rod,ink.rodLight,.5,"ARTWORK"); rod.highlight:SetPoint("TOPLEFT",rod,"TOPLEFT",0,-3)
        rod.highlight:SetPoint("TOPRIGHT",rod,"TOPRIGHT",0,-3)
        rod.bottom=solid(rod,ink.rodDark,.65,"ARTWORK"); rod.bottom:SetPoint("BOTTOMLEFT"); rod.bottom:SetPoint("BOTTOMRIGHT")
        rod.caps={}
        for side=1,2 do
            local outer=circle(rod,ink.rodDark)
            local inner=circle(rod,ink.secondary)
            local shine=circle(rod,ink.rodShine,.6)
            rod.caps[side]={outer,inner,shine}
        end
        rods[index]=rod
    end
    local track=solid(paper,ink.paperLine,.12,"ARTWORK")
    local thumb=solid(paper,ink.paperLine,.6,"ARTWORK")
    local function scrollHint()
        local range=scroll:GetVerticalScrollRange()
        more:SetText(range>1 and (scroll:GetVerticalScroll()<range-1 and addon.Text.cinemaMore or addon.Text.cinemaPrevious) or "")
        local h=scroll:GetHeight()
        local thumbHeight=math.max(22*layout.scale,h*h/math.max(h,child:GetHeight()))
        thumb:SetHeight(thumbHeight)
        thumb:ClearAllPoints(); thumb:SetPoint("TOPLEFT",track,"TOPLEFT",0,
            -((range>0 and scroll:GetVerticalScroll()/range or 0)*(h-thumbHeight)))
        thumb:SetAlpha(range>1 and 1 or 0); track:SetAlpha(range>1 and 1 or 0)
    end
    scroll:SetScript("OnMouseWheel",options.Safe(function(_,delta)
        if not active then return end
        scroll:SetVerticalScroll(math.max(0,math.min(scroll:GetVerticalScrollRange(),
            scroll:GetVerticalScroll()-delta*42*layout.scale)))
        scrollHint()
    end,"quest_scroll"))
    local function text(value,role,size,x,y,width,hex,alpha)
        labelIndex=labelIndex+1
        local object=labels[labelIndex]
        if not object then object=makeLabel(child); labels[labelIndex]=object end
        object:SetWordWrap(true); object:SetNonSpaceWrap(true)
        object:ClearAllPoints(); object:SetPoint("TOPLEFT",child,"TOPLEFT",x,-y)
        font(object,role,size,hex,alpha); object:SetSpacing(t.gap)
        local height=options.Height(object,value,role,size,width)
        -- The shared measuring helper sets the cinematic shadow; ink has none.
        object:SetShadowOffset(0,0)
        return height,object
    end
    local function section(value,y,width)
        local height=text(value,"heading",t.heading,0,y,width,ink.seal)
        return y+height+7*layout.scale
    end
    local function itemRow(index)
        local b=items[index]
        if b then return b end
        b=CreateFrame("Button",nil,child); b:RegisterForClicks("LeftButtonUp")
        b.background=solid(b,ink.paperLine,.065); b.background:SetAllPoints()
        b.light=solid(b,ink.seal,.14,"ARTWORK"); b.light:SetAllPoints(); b.light:SetAlpha(0)
        b.border=solid(b,"ffffff",1,"ARTWORK")
        b.icon=texture(b,"OVERLAY")
        b.name=makeLabel(b); b.quantity=makeLabel(b); b.number=makeLabel(b); b.count=makeLabel(b)
        b.edges={}
        for edge=1,4 do b.edges[edge]=solid(b,ink.seal,.85,"OVERLAY") end
        items[index]=b
        return b
    end
    local function placeItems(list,kind,y,width,choose)
        local s=layout.scale
        local u=t.unit
        local sr,sg,sb=rgb(ink.seal)
        local columns=width>=340*u and 2 or 1
        local cardWidth=(width-(columns-1)*9*s)/columns
        local rowHeight,column=0,0
        for position,item in ipairs(list) do
            itemIndex=itemIndex+1
            local b=itemRow(itemIndex); b.item,b.source,b.choiceValue=item,kind,choose and item.index or nil
            b.light:SetColorTexture(sr,sg,sb,.14)
            local lr,lg,lb=rgb(ink.paperLine); b.background:SetColorTexture(lr,lg,lb,.065)
            for _,edge in ipairs(b.edges) do edge:SetColorTexture(sr,sg,sb,.85) end
            b:Show(); b:ClearAllPoints(); b:SetPoint("TOPLEFT",child,"TOPLEFT",column*(cardWidth+9*s),-y)
            b.name:ClearAllPoints(); b.name:SetPoint("TOPLEFT",b,"TOPLEFT",47*u,-8*u)
            local quality=addon.ItemQuality.Color(item.quality or 1)
            local r,g,blue=rgb(quality)
            font(b.name,"body",t.body)
            b.name:SetTextColor(r*.52,g*.52,blue*.52,1)
            local height=options.Height(b.name,item.name or addon.Text.questUnknownItem,"body",t.body,cardWidth-57*u)
            b.name:SetShadowOffset(0,0)
            local count=addon.QuestPresentation.ItemCount(item,kind=="required")
            b.count:ClearAllPoints(); b.count:SetPoint("TOPLEFT",b,"TOPLEFT",47*u,-8*u-height)
            font(b.count,"note",t.note,ink.paperInkMuted)
            if count~="" then
                height=height+options.Height(b.count,count,"note",t.note,cardWidth-57*u)
                b.count:SetShadowOffset(0,0)
            else b.count:SetText("") end
            b:SetSize(cardWidth,math.max(48*u,height+16*u))
            b.border:ClearAllPoints(); b.border:SetPoint("TOPLEFT",b,"TOPLEFT",6*u,-7*u); b.border:SetSize(34*u,34*u)
            b.border:SetColorTexture(r,g,blue,.95)
            b.icon:ClearAllPoints(); b.icon:SetPoint("CENTER",b.border,"CENTER",0,0); b.icon:SetSize(31*u,31*u)
            b.icon:SetTexture(item.icon or ART.unknownItem)
            b.icon:SetTexCoord(.06,.94,.06,.94)
            font(b.quantity,"note",t.note,"ffffff")
            b.quantity:SetShadowOffset(1,-1)
            b.quantity:ClearAllPoints(); b.quantity:SetPoint("BOTTOMRIGHT",b.icon,"BOTTOMRIGHT",-1*s,1*s)
            b.quantity:SetSize(30*u,t.note*1.6); b.quantity:SetJustifyH("RIGHT")
            b.quantity:SetText(item.quantity and item.quantity>1 and tostring(item.quantity) or "")
            font(b.number,"number",t.number,ink.paperInk)
            b.number:ClearAllPoints(); b.number:SetPoint("TOPLEFT",b,"TOPLEFT",5*s,7*s)
            b.number:SetSize(26*u,t.note*1.6); b.number:SetText(choose and tostring(position) or "")
            b.number:SetWordWrap(false)
            local token=options.Callbacks()
            b:SetScript("OnClick",options.Safe(function()
                if choose and model.moment=="COMPLETE" then token.Choose(position) end
            end,"quest_reward"))
            b:SetScript("OnEnter",options.Safe(function()
                addon.QuestPlatform.ShowItem(b,item,kind,model.quest.id)
                if not b.choiceValue or b.choiceValue~=selected then b.light:SetAlpha(.5) end
            end,"quest_tooltip"))
            b:SetScript("OnLeave",options.Safe(function()
                addon.QuestPlatform.HideItem(b); b.light:SetAlpha(b.choiceValue==selected and 1 or 0)
            end,"quest_tooltip"))
            rowHeight=math.max(rowHeight,b:GetHeight()); column=column+1
            if column==columns or position==#list then y=y+rowHeight+9*s; column=0; rowHeight=0 end
        end
        return y
    end
    local function updateActions()
        if not model then return end
        local s=layout.scale
        local specs=addon.QuestPresentation.Actions(model,selected)
        local buttonHeight=35*s
        for index,spec in ipairs(specs) do
            local b=actions[index]
            if not b then
                b=CreateFrame("Button",nil,footer); b:RegisterForClicks("LeftButtonUp")
                b.fill=solid(b,ink.seal); b.fill:SetAllPoints()
                b.light=solid(b,"ffffff",.13,"ARTWORK"); b.light:SetPoint("TOPLEFT",b,"TOPLEFT",1,-1)
                b.light:SetPoint("TOPRIGHT",b,"TOPRIGHT",-1,-1); b.light:SetHeight(1)
                b.label=makeLabel(b); b.label:SetPoint("CENTER",b,"CENTER",0,0)
                b.label:SetJustifyH("CENTER"); b.label:SetJustifyV("MIDDLE")
                b:SetScript("OnEnter",options.Safe(function() if b.allowed then b:SetAlpha(.86) end end))
                b:SetScript("OnLeave",options.Safe(function() b:SetAlpha(b.allowed and 1 or .4) end))
                actions[index]=b
            end
            local r,g,blue=rgb(ink.seal)
            b.fill:SetColorTexture(r,g,blue,spec.ghost and .09 or 1)
            b:Show(); b:SetSize(math.min(210*s,(layout.paperWidth-78*s-12*s)/#specs),35*s)
            font(b.label,"heading",t.heading,spec.ghost and ink.paperInkStrong or ink.onSeal)
            b.label:SetWordWrap(true)
            local height=options.Height(b.label,spec.text,"heading",t.heading,b:GetWidth()-8*s)
            b.label:SetShadowOffset(0,0); buttonHeight=math.max(buttonHeight,height+8*s)
            b.allowed=spec.enabled; b:SetEnabled(spec.enabled); b:SetAlpha(spec.enabled and 1 or .4)
            local token=options.Callbacks()
            b:SetScript("OnClick",options.Safe(function() if b.allowed then token.Action(spec.key) end end,"quest_action"))
        end
        for index=#specs+1,#actions do actions[index]:Hide() end
        for _,b in ipairs(items) do
            local on=b.choiceValue~=nil and b.choiceValue==selected
            b.light:SetAlpha(on and 1 or 0)
            local w,h=b:GetWidth(),b:GetHeight()
            for _,edge in ipairs(b.edges) do edge:SetAlpha(on and 1 or 0); edge:ClearAllPoints() end
            b.edges[1]:SetPoint("TOPLEFT",b,"TOPLEFT",0,0); b.edges[1]:SetSize(w,1*s)
            b.edges[2]:SetPoint("BOTTOMLEFT",b,"BOTTOMLEFT",0,0); b.edges[2]:SetSize(w,1*s)
            b.edges[3]:SetPoint("TOPLEFT",b,"TOPLEFT",0,0); b.edges[3]:SetSize(1*s,h)
            b.edges[4]:SetPoint("TOPRIGHT",b,"TOPRIGHT",0,0); b.edges[4]:SetSize(1*s,h)
        end
        local width=layout.paperWidth-78*s
        local noteText=addon.QuestPresentation.Note(model)
        font(note,"caption",t.caption,ink.paperInkFaint); note:SetWordWrap(true)
        local noteHeight=t.note*1.6
        if noteText~="" then
            noteHeight=math.max(noteHeight,options.Height(note,noteText,"caption",t.caption,width-19*s))
            note:SetShadowOffset(0,0)
        else note:SetText(""); note:SetSize(width-19*s,noteHeight) end
        local buttonBottom=math.max(29*s,9*s+noteHeight+4*s)
        for index,b in ipairs(actions) do
            if index<=#specs then
                b:SetHeight(buttonHeight); b.label:SetHeight(buttonHeight-8*s)
                b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT",footer,"BOTTOMLEFT",
                    39*s+(index-1)*(b:GetWidth()+12*s),buttonBottom)
            end
        end
        footer:SetHeight(math.max(87*s,buttonBottom+buttonHeight+23*s))
        book:SetAlpha(note:GetText()~="" and .65 or 0)
    end
    local function opening()
        local s=layout.scale
        local p=math.min(1,math.max(0,(elapsed-.08)/.72))
        local eased=1-(1-p)^3
        clip:SetHeight(math.max(1,layout.paperHeight*eased))
        rods[2]:ClearAllPoints(); rods[2]:SetPoint("TOPLEFT",root,"TOPLEFT",-10*s,-layout.paperHeight*eased+8*s)
        local sealAlpha=math.min(1,math.max(0,(elapsed-.45)/.3))
        for _,object in ipairs({sealOuter,sealInner,sealRim,sealCenter,sealCrest}) do object:SetAlpha(sealAlpha) end
        root:SetAlpha(math.min(1,elapsed/.16))
        return elapsed<.82
    end
    local function resize()
        local s=layout.scale
        local reserved=29*s+bandHeight+footer:GetHeight()
        layout.paperHeight=addon.QuestPresentation.PaperHeight(layout,contentHeight,reserved)
        root:SetHeight(layout.paperHeight); paper:SetHeight(layout.paperHeight)
        shadeLeft:SetHeight(layout.paperHeight); shadeRight:SetHeight(layout.paperHeight)
        scroll:SetHeight(math.max(1,layout.paperHeight-reserved)); track:SetHeight(scroll:GetHeight())
        child:SetHeight(contentHeight); scroll:UpdateScrollChildRect()
        scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(),scroll:GetVerticalScrollRange()))
        band:ClearAllPoints(); band:SetPoint("BOTTOMLEFT",paper,"BOTTOMLEFT",39*s,footer:GetHeight())
        more:ClearAllPoints(); more:SetPoint("BOTTOMLEFT",band,"BOTTOMLEFT",0,(bandHeight-hintHeight)/2)
        scrollHint(); opening()
    end
    q.Prepare=prepare
    function q.Place(input,newLayout)
        model,layout=input,newLayout; selected=model.selected; active=true
        t=layout.typography
        local s=layout.scale
        local u=t.unit
        q.Prepare(t)
        ink=model.theme
        local function tint(object,hex,alpha) local r,g,b=rgb(hex); object:SetColorTexture(r,g,b,alpha) end
        local function vertex(object,hex,alpha) local r,g,b=rgb(hex); object:SetVertexColor(r,g,b,alpha) end
        -- Opacidade das peças: fundo do papel e do rodapé; texto, varetas e selo continuam inteiros.
        local fade=layout.paperAlpha or 1
        tint(base,ink.paper,fade); tint(footerTint,ink.paperFooter,.93*fade); tint(footerRule,ink.paperRule,.25)
        grain:SetAlpha(.48*fade)
        tint(track,ink.paperLine,.12); tint(thumb,ink.paperLine,.6)
        local lr,lg,lb=rgb(ink.paperLine)
        for _,pair in ipairs({{shadeLeft,"HORIZONTAL",.48,0},{shadeRight,"HORIZONTAL",0,.48},
            {shadeTop,"VERTICAL",0,.28},{shadeBottom,"VERTICAL",.28,0}}) do
            pair[1]:SetGradient(pair[2],CreateColor(lr*.75,lg*.75,lb*.75,pair[3]),CreateColor(lr*.75,lg*.75,lb*.75,pair[4]))
        end
        local dr,dg,db=rgb(ink.rodDark); local wr,wg,wb=rgb(ink.rod)
        for _,rod in ipairs(rods) do
            rod.wood:SetGradient("VERTICAL",CreateColor(dr,dg,db,1),CreateColor(wr,wg,wb,1))
            tint(rod.highlight,ink.rodLight,.5); tint(rod.bottom,ink.rodDark,.65)
            for _,cap in ipairs(rod.caps) do
                vertex(cap[1],ink.rodDark,1); vertex(cap[2],ink.secondary,1); vertex(cap[3],ink.rodShine,.6)
            end
        end
        vertex(sealOuter,ink.sealDark,1); vertex(sealRim,ink.sealRim,.28)
        -- Escala da peça: o deslocamento da âncora fica na medida do próprio pergaminho.
        local k=layout.paperScale or 1
        root:SetScale(k)
        root:Show(); root:ClearAllPoints(); root:SetPoint("TOPLEFT",parent,"TOPLEFT",layout.paperLeft/k,-layout.paperTop/k)
        root:SetSize(layout.paperWidth,layout.paperHeight)
        clip:ClearAllPoints(); clip:SetPoint("TOPLEFT",root,"TOPLEFT",0,0); clip:SetWidth(layout.paperWidth)
        paper:SetSize(layout.paperWidth,layout.paperHeight)
        shadeLeft:SetSize(27*s,layout.paperHeight); shadeLeft:SetPoint("TOPLEFT",paper,"TOPLEFT",0,0)
        shadeRight:SetSize(27*s,layout.paperHeight); shadeRight:SetPoint("TOPRIGHT",paper,"TOPRIGHT",0,0)
        shadeTop:SetSize(layout.paperWidth,24*s); shadeTop:SetPoint("TOPLEFT",paper,"TOPLEFT",0,0)
        shadeBottom:SetSize(layout.paperWidth,24*s); shadeBottom:SetPoint("BOTTOMLEFT",paper,"BOTTOMLEFT",0,0)
        local width=layout.paperWidth-78*s
        local proseWidth=math.min(width,options.Width(addon.Conversation.LINE_SAMPLE,"body",t.body))
        footer:ClearAllPoints(); footer:SetPoint("BOTTOMLEFT",paper,"BOTTOMLEFT",0,0)
        footer:SetSize(layout.paperWidth,87*s); footerRule:SetHeight(1*s)
        scroll:ClearAllPoints(); scroll:SetPoint("TOPLEFT",paper,"TOPLEFT",39*s,-29*s)
        scroll:SetSize(width,layout.paperHeight-140*s)
        child:SetWidth(width)
        track:ClearAllPoints(); track:SetPoint("TOPLEFT",scroll,"TOPRIGHT",15*s,0); track:SetSize(2*s,scroll:GetHeight())
        thumb:SetWidth(2*s)
        for index,rod in ipairs(rods) do
            rod:SetSize(layout.paperWidth+20*s,19*s)
            if index==1 then rod:ClearAllPoints(); rod:SetPoint("TOPLEFT",root,"TOPLEFT",-10*s,8*s) end
            rod.highlight:SetHeight(3*s); rod.bottom:SetHeight(3*s)
            for side,cap in ipairs(rod.caps) do
                cap[1]:ClearAllPoints(); cap[1]:SetPoint(side==1 and "LEFT" or "RIGHT",rod,side==1 and "LEFT" or "RIGHT",0,0)
                cap[1]:SetSize(25*s,25*s)
                cap[2]:SetPoint("CENTER",cap[1],"CENTER",0,0); cap[2]:SetSize(19*s,19*s)
                cap[3]:SetPoint("TOPLEFT",cap[2],"TOPLEFT",3*s,-2*s); cap[3]:SetSize(8*s,5*s)
            end
        end
        local sealHex=ink.seal
        local r,g,b=rgb(sealHex)
        local pr,pg,pb=rgb(ink.paper)
        for _,object in ipairs({ruleLeft,ruleRight,diamond}) do object:SetColorTexture(r,g,b,.55) end
        for _,object in ipairs({sealInner,sealCenter}) do object:SetVertexColor(r,g,b,1) end
        sealOuter:SetPoint("TOPRIGHT",root,"TOPRIGHT",-24*s,-7*s); sealOuter:SetSize(57*u,57*u)
        sealInner:SetPoint("CENTER",sealOuter,"CENTER",0,1*u); sealInner:SetSize(53*u,53*u)
        sealRim:SetPoint("CENTER",sealOuter,"CENTER",0,1*u); sealRim:SetSize(41*u,41*u)
        sealCenter:SetPoint("CENTER",sealOuter,"CENTER",0,1*u); sealCenter:SetSize(37*u,37*u)
        addon.ThemeArt.Apply({sealCrest},model.theme); sealCrest:SetPoint("CENTER",sealOuter,"CENTER",0,1*s)
        sealCrest:SetSize(25*u,25*u); do local cr,cg,cb=rgb(ink.sealRim); sealCrest:SetVertexColor(cr,cg,cb,.9) end
        labelIndex,itemIndex=0,0
        local y=0
        y=y+text(model.paper.kind or addon.Text.questKinds[model.moment],"caption",t.caption,0,y,width-45*s,sealHex)+4*s
        if model.npc then
            local byline=(model.npc.name or "")..(model.npc.title and " · "..model.npc.title or "")
            if byline~="" then y=y+text(byline,"caption",t.caption,0,y,width,ink.paperInkMuted)+5*s end
        end
        y=y+text(model.paper.title,"title",t.title,0,y,width,ink.paperInkStrong)+11*s
        for _,object in ipairs({ruleLeft,ruleRight,diamond}) do object:Show(); object:ClearAllPoints() end
        ruleLeft:SetPoint("TOPLEFT",child,"TOPLEFT",0,-y); ruleLeft:SetSize(width/2-15*s,1*s)
        ruleRight:SetPoint("TOPRIGHT",child,"TOPRIGHT",0,-y); ruleRight:SetSize(width/2-15*s,1*s)
        diamond:SetPoint("CENTER",ruleLeft,"RIGHT",15*s,0); diamond:SetSize(5*s,5*s)
        y=y+18*s
        for index,part in ipairs(addon.Conversation.Paragraphs(model.paper.text)) do
            local drop,rest=nil,part.text
            if index==1 then drop,rest=addon.QuestPresentation.Drop(part.text) end
            local dropWidth=drop and options.Width(drop,"initial",t.initial,true)
            local capWidth=type(dropWidth)=="number" and dropWidth>0 and dropWidth<math.huge
                and math.max(t.initial*.8,math.ceil(dropWidth+4*u)) or nil
            local inset=capWidth and capWidth+7*u
            if inset and (inset>proseWidth*.35 or proseWidth-inset<170*u) then inset=nil end
            local before=labelIndex
            if inset then
                local _,dropObject=text(drop,"initial",t.initial,0,y,capWidth,sealHex)
                dropObject:SetWordWrap(false); dropObject:SetNonSpaceWrap(false)
                local ok,actual=pcall(dropObject.GetUnboundedStringWidth,dropObject)
                if not ok or issecretvalue and issecretvalue(actual)
                    or type(actual)~="number" or actual~=actual or actual<=0 or actual>capWidth then
                    dropObject:Hide(); labelIndex=before; inset=nil
                end
            end
            local split
            if inset then
                -- A capitular cobre duas linhas (três se a letra medida for mais alta que duas).
                -- Parágrafo que não preenche essas linhas ao lado dela aparece normal, sem vão.
                local dropObject=labels[labelIndex]
                local capMeasured=dropObject:GetStringHeight()+2*u
                local need=capMeasured>t.line*2+t.gap and 3 or 2
                local position,lineStart,lines=1,1,1
                while position<=#rest do
                    local _,finish=rest:find("%S+%s*",position)
                    if not finish then break end
                    if options.Width(rest:sub(lineStart,finish),"body",t.body)>proseWidth-inset then
                        if lines==need then split=position-1; break end
                        lines=lines+1; lineStart=position
                    end
                    position=finish+1
                end
                if not split and lines==need then split=#rest end
                if split then
                    local headHeight,headObject=text(rest:sub(1,split),"body",t.body,inset,y,proseWidth-inset)
                    if headHeight+t.gap<capMeasured then headObject:Hide(); labelIndex=labelIndex-1; split=nil
                    else
                        dropObject:SetHeight(math.max(capMeasured,dropObject:GetStringHeight()))
                        y=y+headHeight
                        if split<#rest then y=y+text(rest:sub(split+1),"body",t.body,0,y,proseWidth) end
                    end
                end
                if not split then dropObject:Hide(); labelIndex=before end
            end
            if not split then y=y+text(part.text,"body",t.body,0,y,proseWidth) end
            y=y+13*s
        end
        if model.paper.objectiveText and model.paper.objectiveText~="" or #model.paper.objectives>0 then
            y=section(addon.Text.questObjectives,y+4*s,width)
            if model.paper.objectiveText and model.paper.objectiveText~="" then
                y=y+text(model.paper.objectiveText,"body",t.body,0,y,proseWidth)+8*s
            end
            for index,objective in ipairs(model.paper.objectives) do
                local marker=markers[index]
                if not marker then
                    marker={solid(child,sealHex,.7,"ARTWORK"),solid(child,ink.paper,1,"ARTWORK")}
                    for _,object in ipairs(marker) do object:SetRotation(math.pi/4) end
                    markers[index]=marker
                end
                marker[1]:Show(); marker[1]:ClearAllPoints()
                marker[1]:SetColorTexture(r,g,b,.7)
                marker[1]:SetPoint("TOPLEFT",child,"TOPLEFT",1*s,-y-7*s); marker[1]:SetSize(7*s,7*s)
                marker[2]:SetColorTexture(pr,pg,pb,1); marker[2]:ClearAllPoints(); marker[2]:SetPoint("CENTER",marker[1],"CENTER",0,0)
                marker[2]:SetSize(4*s,4*s); marker[2]:SetAlpha(objective.finished and 0 or 1); marker[2]:Show()
                local caption,count=addon.QuestPresentation.Objective(objective)
                local reserve=count~="" and math.max(50*s,options.Width(count,"number",t.number)+4*s) or 0
                local height=text(caption,"body",t.body,17*s,y,width-21*s-reserve,
                    objective.finished and ink.paperInkFaint or ink.paperInkStrong)
                if count~="" then
                    local countHeight=text(count,"number",t.number,width-reserve,y+3*s,reserve,ink.paperInkMuted)
                    height=math.max(height,countHeight)
                end
                y=y+height+5*s
            end
            y=y+9*s
        end
        for index=#model.paper.objectives+1,#markers do
            for _,object in ipairs(markers[index]) do object:Hide() end
        end
        if #model.paper.requiredItems>0 then
            y=section(addon.Text.questRequired,y,width)
            y=placeItems(model.paper.requiredItems,"required",y,width,false)+8*s
        end
        if #model.paper.choices>0 then
            y=section(model.moment=="COMPLETE" and addon.Text.questChoose or addon.Text.questRewards,y,width)
            y=placeItems(model.paper.choices,"choice",y+4*s,width,model.moment=="COMPLETE")+8*s
        end
        if #model.paper.fixed>0 then
            y=section(#model.paper.choices>0 and addon.Text.questReceive or addon.Text.questRewards,y,width)
            y=placeItems(model.paper.fixed,"reward",y,width,false)+8*s
        end
        if #model.paper.choices==0 and #model.paper.fixed==0
            and ((model.paper.money or 0)>0 or (model.paper.experience or 0)>0) then
            y=section(addon.Text.questRewards,y,width)
        end
        if model.paper.money and model.paper.money>0 then
            local money=model.paper.money
            local values={math.floor(money/10000),math.floor(money/100)%100,money%100}
            local x,height=0,0
            for index,value in ipairs(values) do
                if value>0 then
                    if not coins[index] then coins[index]=texture(child,"ARTWORK") end
                    coins[index]:Show(); coins[index]:SetTexture(ART.coins[index])
                    coins[index]:ClearAllPoints(); coins[index]:SetPoint("TOPLEFT",child,"TOPLEFT",x,-y-4*s)
                    coins[index]:SetSize(16*u,16*u)
                    local caption=tostring(value).." "..addon.Text.questCoins[index]
                    local used=options.Width(caption,"body",t.body)+3*s
                    local lineHeight=text(caption,"body",t.body,x+20*s,y,used,ink.paperGold)
                    height=math.max(height,lineHeight)
                    x=x+20*s+used+12*s
                elseif coins[index] then coins[index]:Hide() end
            end
            y=y+height+5*s
        else
            for _,coin in pairs(coins) do coin:Hide() end
        end
        if model.paper.experience and model.paper.experience>0 then
            y=y+text(string.format(addon.Text.questExperience,tostring(model.paper.experience)),
                "body",t.body,0,y,width,ink.paperInkMuted)+5*s
        end
        for index=labelIndex+1,#labels do labels[index]:Hide() end
        for index=itemIndex+1,#items do items[index]:Hide() end
        -- Meia linha de folga: rolado até o fim, a última linha fica inteira acima da faixa da dica.
        contentHeight=math.max(1,y+12*s+t.line*.5)
        -- Measure in the final fonts at the final width before choosing height.
        -- All resizing happens in this layout pass, without replaying opening.
        font(more,"caption",t.caption,ink.paperInkFaint)
        more:SetWordWrap(false); more:SetNonSpaceWrap(false); more:SetWidth(width)
        hintHeight=t.note*1.6
        for _,caption in ipairs({addon.Text.cinemaMore,addon.Text.cinemaPrevious}) do
            more:SetText(caption)
            local measured=more:GetStringHeight()
            if type(measured)=="number" and measured==measured and measured<math.huge then hintHeight=math.max(hintHeight,measured) end
        end
        more:SetText(""); more:SetHeight(hintHeight)
        bandHeight=math.max(24*s,hintHeight+8*s); band:SetSize(width,bandHeight)
        font(note,"caption",t.caption,ink.paperInkFaint)
        note:ClearAllPoints(); note:SetPoint("BOTTOMLEFT",footer,"BOTTOMLEFT",58*s,9*s); note:SetSize(width-19*s,16*s)
        note:SetWordWrap(false)
        book:ClearAllPoints(); book:SetPoint("BOTTOMLEFT",footer,"BOTTOMLEFT",39*s,9*s); book:SetSize(13*u,13*u)
        updateActions(); resize()
    end
    function q.Selection(value) selected=value; model.selected=value; updateActions(); resize() end
    function q.Recorded(kind) if model then model.recorded=kind; updateActions(); resize() end end
    function q.Start() elapsed=0; scroll:SetVerticalScroll(0) end
    function q.Advance(delta)
        if not active then return false end
        elapsed=math.min(.82,elapsed+delta)
        return opening()
    end
    function q.IsAnimating() return active and elapsed<.82 end
    -- Inspeção do autoteste: o contêiner com o tamanho do pergaminho.
    function q.Surface() return root end
    function q.Hide()
        active=false; root:Hide()
        for _,item in ipairs(items) do addon.QuestPlatform.HideItem(item) end
        model=nil
    end
    return q
end
