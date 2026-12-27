local _,addon=...
local V,K={},addon.Window.Kit
addon.ActionView=V

local function plate(view)
    view.leather=K.roundRect(view.frame,"BACKGROUND",-4)
    view.edge=K.ringRect(view.frame,"BORDER",0,"ring9_1")
end
function V.Dock(view)
    plate(view)
    view.grain=K.texture(view.frame,"BACKGROUND",-2,"grain","REPEAT","REPEAT")
    view.seam=K.ringRect(view.frame,"BORDER",1,"ring9_1")
    view.gem=K.texture(view.frame,"OVERLAY",1)
    view.gem:SetRotation(math.pi/4)
    view.page=K.label(view.frame)
end
function V.Tray(row)
    plate(row)
end
local function cooldown(parent)
    local cd=CreateFrame("Cooldown",nil,parent,"CooldownFrameTemplate")
    cd:SetAllPoints()
    cd:SetDrawEdge(false)
    cd:SetHideCountdownNumbers(false)
    cd:EnableMouse(false)
    return cd
end
function V.Button(b)
    b.icon=K.texture(b.frame,"ARTWORK",0)
    b.icon:SetTexCoord(.075,.925,.075,.925)
    b.cd=cooldown(b.frame)
    b.charge=cooldown(b.frame)
    b.charge:SetDrawSwipe(false)
    b.charge:SetDrawEdge(true)
    b.charge:SetHideCountdownNumbers(true)
    local face=CreateFrame("Frame",nil,b.frame)
    face:SetAllPoints()
    face:SetFrameLevel(b.charge:GetFrameLevel()+2)
    b.edge=K.ringRect(face,"BORDER",0,"ring3_1")
    b.glow=K.texture(face,"ARTWORK",1)
    b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.glow:SetBlendMode("ADD")
    b.key,b.count,b.seconds=K.label(face),K.label(face),K.label(face)
    for _,label in ipairs({b.key,b.count,b.seconds}) do
        local shade=K.texture(face,"ARTWORK",-1)
        shade:SetPoint("TOPLEFT",label,"TOPLEFT",-1,0)
        shade:SetPoint("BOTTOMRIGHT",label,"BOTTOMRIGHT",1,0)
        K.tint(shade,"090711",.92)
    end
    if b.command then
        b.arrowBg=K.texture(face,"OVERLAY",2)
        b.arrow=K.texture(face,"OVERLAY",3,"arrowUp")
        b.arrow:Hide(); b.arrowBg:Hide()
    end
    b.key:SetPoint("TOPRIGHT",-3,-1)
    b.count:SetPoint("BOTTOMRIGHT",-3,1)
    b.seconds:SetPoint("CENTER")
    b.key:SetJustifyH("RIGHT")
    b.count:SetJustifyH("RIGHT")
    b.grid=CreateFrame("Frame",nil,b.frame)
    b.grid:SetAllPoints()
    b.dashes={}
    for i=1,16 do b.dashes[i]=K.texture(b.grid) end
    b.frame:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square","ADD")
    b.frame:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
end
local function font(ts,label)
    ts.font(label,"number","ffffff")
    label.nerdContrastBg="090711"
    label:SetWordWrap(false)
    label:SetShadowColor(0,0,0,1)
    label:SetShadowOffset(1,-1)
    local path,size=label:GetFont()
    label:SetFont(path,size,"OUTLINE")
end
function V.Arrow(b,show,open)
    if not b.arrow or not show and not b.arrow:IsShown() then return end
    b.arrow:SetShown(show==true)
    b.arrowBg:SetShown(show==true)
    b.arrowOpen=show and open==true or false
    K.tint(b.arrow,b.arrowOpen and "ffffff" or b.arrowColor,1)
    K.tint(b.arrowBg,b.arrowOpen and b.arrowAccent or "090711",.98)
end
local function buttonLayout(b,s,t,ts)
    if b.arrow then
        local edge=math.ceil(math.max(s*.29,13/UIParent:GetEffectiveScale()))
        b.arrowColor=t.metalHi or t.metal
        b.arrowAccent=t.accent or t.metal
        K.anchor(b.arrowBg,b.frame,(s-edge)/2-1,0,edge+2,edge+1)
        K.anchor(b.arrow,b.frame,(s-edge)/2,0,edge,edge)
    end
    b.frame:SetSize(s,s)
    K.anchor(b.icon,b.frame,s*.055,s*.055,s*.89,s*.89)
    b.edge.Place(0,0,s,s,.12*s,.048*s)
    b.metal=t.metal
    K.anchor(b.glow,b.frame,-.35*s,-.35*s,1.7*s,1.7*s)
    font(ts,b.key); font(ts,b.count); font(ts,b.seconds)
    font(ts,b.cd:GetCountdownFontString())
    for i,dash in ipairs(b.dashes) do
        local x=.16+((i-1)%4)*.18
        local y=(i-1)%8<4 and .16 or .84
        if i<=8 then K.anchor(dash,b.frame,x*s,y*s,.11*s,1)
        else K.anchor(dash,b.frame,y*s,x*s,1,.11*s) end
        K.tint(dash,t.metalHi or t.metal,.58)
    end
end

V.ButtonLayout=buttonLayout
function V.RefreshMenus(root)

    addon.ActionFlyouts.Refresh(root.frame,root.side,root.theme,root.typesetter)
end
-- Medidas do bloco, também usadas pelas janelas do jogador e do alvo quando as barras estão desligadas.
function V.Block(count,settings,dock)
    local sizes=addon.FontAPI.Scale(settings.Read("textSize"))
    local width,height=UIParent:GetWidth(),UIParent:GetHeight()
    local unit=math.min(width,height*3440/1440)/100
    local side=math.ceil(math.max(36/UIParent:GetEffectiveScale(),sizes.number*2.65,sizes.body*addon.Typography.CLICK,
        math.min(unit*2.02*settings.Read("interfaceScale")/100,width/17)))
    local layouts={}
    local widest=0
    local changed=false
    for n=1,3 do
        local key="actionRow"..n
        local scale,space=settings.Read(key.."Scale"),settings.Read(key.."Gap")
        local size=side*scale/100
        local gap=side*.08*space/100
        local row={side=size,gap=gap}
        layouts[n]=row
        if n<=count then
            widest=math.max(widest,12.14*size+11*gap)
            changed=changed or scale~=100 or space~=100
        end
    end
    -- Preserve o desenho original. Nos ajustes, reserve a largura mínima das janelas
    -- e reduza primeiro os intervalos, depois a escala comum, sem gravar o ajuste.
    local margin=side*1.24
    local available=width-2*math.max(side*8.6,sizes.number*13+side*3.2)-margin
    if changed and widest>available then
        local factor=1
        for n=1,count do
            local row=layouts[n]
            if row.gap>0 then factor=math.min(factor,math.max(0,(available-row.side*12.14)/(11*row.gap))) end
        end
        widest=0
        for n=1,count do
            local row=layouts[n]
            row.gap=row.gap*factor
            widest=math.max(widest,12.14*row.side+11*row.gap)
        end
        if widest>available then
            local ratio=math.max(1,available)/widest
            for n=1,count do
                local row=layouts[n]
                row.side,row.gap=row.side*ratio,row.gap*ratio
            end
            widest=math.max(1,available)
        end
    end
    local w,h=widest+margin,side*.6
    for n,row in ipairs(layouts) do
        row.pad=row.side*.07
        row.width=row.side*12+11*row.gap+2*row.pad
        row.height=row.side+2*row.pad
        row.bottom=h-side*.3
        if n<=count then h=h+row.height+(n<count and side*.11 or 0) end
    end
    if not changed then
        local tw,th=side*12.88+side*.14,side*1.14
        w,h=tw+margin,th+(count-1)*(th+side*.11)+side*.6
        for n,row in ipairs(layouts) do row.bottom=side*.3+(n-1)*(th+side*.11) end
    end

    local bottom=dock and dock.top or height-.9*unit
    return {rows=layouts,side=side,left=(width-w)/2,top=bottom-h,width=w,height=h,bottom=bottom},sizes
end
-- Contorno único do bloco com as janelas do jogador, à esquerda, e do alvo, à direita (Tela 1). Tudo em coordenadas da
-- raiz das barras. left e right trazem a borda externa (x), o topo (y) e level, quando o topo é o mesmo das barras.
local function contour(o,frame,sub,w,h,bars,left,right,inset,e,r,round,ring)
    if not o.c then
        o.c,o.s,o.k={},{},K.texture(frame,"BORDER",sub,ring)
        for i=1,6 do o.c[i]=K.texture(frame,"BORDER",sub,"ring9_1") end
        for i=1,9 do o.s[i]=K.texture(frame,"BORDER",sub) end
        o.k2=K.texture(frame,"BORDER",sub,ring)
    end
    for _,list in ipairs({o.c,o.s}) do for _,part in ipairs(list) do part:Hide() end end
    o.k:Hide(); o.k2:Hide()
    local corners,lines=0,0
    local function corner(x,y,quad)
        corners=corners+1
        local c=o.c[corners]
        K.anchor(c,frame,x,y,r,r); c:SetTexCoord(unpack(K.QUAD[quad])); c:Show()
    end
    local function line(x,y,lw,lh) lines=lines+1; K.anchor(o.s[lines],frame,x,y,lw,lh); o.s[lines]:Show() end
    local function hollow(k,x,y,quad) K.anchor(k,frame,x,y,round,round); k:SetTexCoord(unpack(K.QUAD[quad])); k:Show() end
    local L,R,B=(left and left.x or 0)+inset,(right and right.x or w)-inset,h-inset
    local bt=bars+inset
    local lt,rt=left and left.y+inset or bt,right and right.y+inset or bt
    corner(L,lt,1); corner(L,B-r,3); corner(R-r,B-r,4); corner(R-r,rt,2)
    line(L,lt+r,e,B-lt-2*r); line(L+r,B-e,R-L-2*r,e); line(R-e,rt+r,e,B-rt-2*r)
    -- O alto é traçado da esquerda para a direita. x é onde o próximo trecho começa.
    local x=L+r
    if left and not left.level then
        if lt>bt then
            -- Janela mais baixa: o contorno sobe pelo lado esquerdo das barras.
            line(x,lt,inset+e-round-x,e); line(inset,bt+r,e,lt+e-round-bt-r)
            corner(inset,bt,1); hollow(o.k,inset+e-round,lt+e-round,4)
            x=inset+r
        else
            -- Janela mais alta (uma linha): o contorno desce até as barras.
            line(x,lt,-inset-r-x,e); line(-inset-e,lt+r,e,bt+e-round-lt-r)
            corner(-inset-r,lt,2); hollow(o.k,-inset-e,bt+e-round,3)
            x=round-inset-e
        end
    end
    if right and not right.level then
        if rt>bt then
            line(x,bt,w-inset-r-x,e); line(w-inset-e,bt+r,e,rt+e-round-bt-r)
            corner(w-inset-r,bt,2); hollow(o.k2,w-inset-e,rt+e-round,3)
            x=w-inset-e+round
        else
            line(x,bt,w+inset+e-round-x,e); line(w+inset,rt+r,e,bt+e-round-rt-r)
            corner(w+inset,rt,1); hollow(o.k2,w+inset+e-round,bt+e-round,4)
            x=w+inset+r
        end
    end
    line(x,rt,R-r-x,e)
end
local function paint(o,hex,alpha)
    for _,part in ipairs(o.c) do K.tint(part,hex,alpha) end
    for _,part in ipairs(o.s) do K.tint(part,hex,alpha) end
    K.tint(o.k,hex,alpha); K.tint(o.k2,hex,alpha)
end
local function union(root,own,other,block,t)
    local joined=own~=nil or other~=nil
    for _,part in ipairs({root.leather,root.edge,root.seam}) do part.SetShown(not joined) end
    local u=root.union
    if not joined then
        if u then
            for _,part in ipairs({u.bars,u.player,u.target}) do part.SetShown(false) end
            for _,part in ipairs({u.fill,u.fill2,u.grain,u.grain2}) do part:Hide() end
            for _,o in ipairs({u.edge,u.seam}) do
                for _,list in ipairs({o.c,o.s}) do for _,part in ipairs(list) do part:Hide() end end
                o.k:Hide(); o.k2:Hide()
            end
        end
        return
    end
    local frame,side,w,h=root.frame,block.side,block.width,block.height
    if not u then
        u={edge={},seam={}}
        for _,name in ipairs({"bars","player","target"}) do u[name]=K.roundRect(frame,"BACKGROUND",-4) end
        for _,name in ipairs({"fill","fill2"}) do u[name]=K.texture(frame,"BACKGROUND",-3,"fillet") end
        for _,name in ipairs({"grain","grain2"}) do u[name]=K.texture(frame,"BACKGROUND",-2,"grain","REPEAT","REPEAT") end
        root.union=u
    end
    local left=own and {x=own.left-block.left,y=own.top-block.top}
    local right=other and {x=other.left+other.width-block.left,y=other.top-block.top}
    -- Diferença de altura pequena demais para uma curva: os topos se igualam no mais alto.
    local bt,changed=0,true
    while changed do
        changed=false
        for _,p in ipairs({left or right,left and right}) do
            if p and not p.level and math.abs(p.y-bt)<.9*side/2.02 then p.level,bt,changed=true,math.min(bt,p.y),true end
        end
    end
    local top=bt
    for _,p in ipairs({left or right,left and right}) do
        if p then
            if p.level then p.y=bt end
            top=math.min(top,p.y)
        end
    end
    local function shade(y) return K.mix(t.cover2,(y-top)/(h-top),t.cover1) end
    local function leather(o,x,y,width,round)
        o.Place(x,y,width,h-y,.32*side,round)
        o.Color(shade(y),1,t.cover2,1)
        o.SetShown(true)
        for i=1,4 do o.c[i]:SetShown(round[i]) end
    end
    leather(u.bars,0,bt,w,{not left or left.y>bt,not right or right.y>bt,not left,not right})
    if left then leather(u.player,left.x,left.y,-left.x+(left.y<bt and 0 or 1),{true,left.y<bt,true,false})
    else u.player.SetShown(false) end
    if right then
        local from=right.y<bt and w or w-1
        leather(u.target,from,right.y,right.x-from,{right.y<bt,true,false,true})
    else u.target.SetShown(false) end
    local e=side*.056
    contour(u.edge,frame,0,w,h,bt,left,right,0,e,.32*side,5*e,"ring5_1")
    contour(u.seam,frame,1,w,h,bt,left,right,4,1,.24*side,.24*side,"ring9_1")
    paint(u.edge,t.metal,1)
    paint(u.seam,t.metalHi or t.metal,.52)
    local round=5*e
    local function fillet(o,p,x,flip)
        o:SetShown(p~=nil and not p.level)
        if not p or p.level then return end
        local low=p.y>bt
        local y=(low and p.y or bt)+e-round
        K.anchor(o,frame,x(low),y,round,round)
        if low==flip then o:SetTexCoord(1,0,0,1) else o:SetTexCoord(0,1,0,1) end
        K.tint(o,shade(y+round/2),1)
    end
    fillet(u.fill,left,function(low) return low and e-round or -e end,false)
    fillet(u.fill2,right,function(low) return low and w-e or w+e-round end,true)
    local function grain(o,p,x,width)
        o:SetShown(p~=nil)
        if not p then return end
        K.anchor(o,frame,x,p.y+4,width,h-p.y-8)
        o:SetTexCoord(0,width/180,0,(h-p.y)/180)
    end
    grain(u.grain,left,left and left.x+4,left and -left.x-4)
    grain(u.grain2,right,w,right and right.x-w-4)
end
function V.Layout(root,rows,count,settings,dock,player,target)
    local block,sizes=V.Block(count,settings,dock)
    local ts=K.Typesetter(function() return sizes end)
    local t=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),nil,addon.DialogueThemes.Fixed(settings.Get()))
    local side=block.side
    root.side,root.theme,root.typesetter,root.block=side,t,ts,block
    local ok,fault=addon.DiagnosticAPI.Try(V.RefreshMenus,root)
    if not ok then
        if fault.message=="font_pending" then error("font_pending",0) end
        addon.DiagnosticAPI.Record("interface","action_button_failed",fault,{stage="flyout"})
    end
    local gap=side*.08
    local w,h=block.width,block.height
    K.anchor(root.frame,UIParent,block.left,block.top,w,h)
    root.leather.Place(0,0,w,h,.32*side)
    root.leather.Color(t.cover1,1,t.cover2,1)
    K.anchor(root.grain,root.frame,4,4,w-8,h-8)
    root.grain:SetTexCoord(0,w/180,0,h/180)
    root.edge.Place(0,0,w,h,.32*side,side*.056)
    root.edge.Color(t.metal,1)
    root.seam.Place(4,4,w-8,h-8,.24*side,1)
    root.seam.Color(t.metalHi or t.metal,.52)
    local other=target and target(block)
    union(root,player and player(block),other,block,t)
    K.anchor(root.gem,root.frame,w/2-.09*side,h-.24*side,.18*side,.18*side)
    K.vertical(root.gem,t.metalHi or t.metal,1,t.accent or t.metal,1)
    font(ts,root.page)
    root.page:ClearAllPoints()
    root.page:SetPoint("CENTER",root.frame,"BOTTOMLEFT",side*.34,side*.3+block.rows[1].height/2)
    for n,row in ipairs(rows) do
        row.frame:SetShown(n<=count)
        local g=block.rows[n]
        local side,gap,pad,tw,th=g.side,g.gap,g.pad,g.width,g.height
        K.anchor(row.frame,root.frame,(w-tw)/2,h-g.bottom-th,tw,th)
        row.leather.Place(0,0,tw,th,.16*side)
        row.leather.Color("090711",1,"20172b",1)
        row.edge.Place(0,0,tw,th,.16*side,1)
        row.edge.Color(t.metal,.55)
        for i,b in ipairs(row.buttons) do
            K.anchor(b.frame,row.frame,pad+(i-1)*(side+gap),pad,side,side)
            buttonLayout(b,side,t,ts)
        end
    end
    root.exit:SetSize(side,side)
    -- A saída do veículo fica ao lado do bloco. Com o alvo ligado, depois da janela dele ou, sem espaço, acima dela.
    root.exit:ClearAllPoints()
    local right,over=other and other.reach and other.reach.right or 0,other and other.reach and other.reach.top or 0
    if not other then root.exit:SetPoint("BOTTOMLEFT",root.frame,"BOTTOMRIGHT",gap,0)
    elseif other.left+other.width+right+gap+side<=UIParent:GetWidth() then
        root.exit:SetPoint("BOTTOMLEFT",root.frame,"BOTTOMRIGHT",other.width+right+gap,0)
    else root.exit:SetPoint("BOTTOMRIGHT",root.frame,"BOTTOMRIGHT",other.width,math.max(other.height+over,h)+gap) end
end

function V.Tint(b,far,mana,usable)
    if far then b.icon:SetVertexColor(1,.32,.27)
    elseif mana then b.icon:SetVertexColor(.35,.52,1)
    elseif usable==false then b.icon:SetVertexColor(.48,.48,.48)
    else b.icon:SetVertexColor(1,1,1) end
    K.ink(b.key,far and "ff9487" or "fff8ed")
end
function V.Paint(b,icon,key,count,active,proc,auto,grid,seconds)
    b.grid:SetShown(not icon and grid==true)

    b.icon:SetShown(icon~=nil)
    b.edge.SetShown(icon~=nil)
    b.key:SetText((icon or grid) and b.showKeys~=false and key or "")
    b.count:SetText(count)
    b.seconds:SetText(seconds or "")
    b.glow:SetShown(proc==true or auto==true)
    if icon then
        b.icon:SetTexture(icon)
        b.edge.Color(active and "74ff98" or auto and "ff8675" or b.metal,1)
        K.tint(b.glow,proc and "ffcf45" or "ff5346",1)
    end
end
