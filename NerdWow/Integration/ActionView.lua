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
-- Medidas do bloco, também usadas pela janela do jogador quando as barras estão desligadas.
function V.Block(count,settings,dock)
    local sizes=addon.FontAPI.Scale(settings.Read("textSize"))
    local width,height=UIParent:GetWidth(),UIParent:GetHeight()
    local unit=math.min(width,height*3440/1440)/100
    local side=math.ceil(math.max(36/UIParent:GetEffectiveScale(),sizes.number*2.65,sizes.body*addon.Typography.CLICK,
        math.min(unit*2.02*settings.Read("interfaceScale")/100,width/17)))
    local tw,th=side*12.88+side*.14,side*1.14
    local w,h=tw+side*1.24,th+(count-1)*(th+side*.11)+side*.6
    local bottom=dock and dock.top or height-.9*unit
    return {side=side,left=(width-w)/2,top=bottom-h,width=w,height=h,bottom=bottom},sizes
end
-- Contorno único do bloco com a janela do jogador (Tela 1). Tudo em coordenadas da raiz das barras: p.x é negativo.
local function contour(o,frame,sub,p,w,h,inset,e,r,round,ring,curve)
    if not o.c then
        o.c,o.s={},{}
        for i=1,5 do o.c[i]=K.texture(frame,"BORDER",sub,"ring9_1") end
        o.k=K.texture(frame,"BORDER",sub,ring)
        for i=1,6 do o.s[i]=K.texture(frame,"BORDER",sub) end
    end
    for _,list in ipairs({o.c,o.s}) do for _,part in ipairs(list) do part:Hide() end end
    o.k:Hide()
    local function corner(i,x,y,quad)
        K.anchor(o.c[i],frame,x,y,r,r); o.c[i]:SetTexCoord(unpack(K.QUAD[quad])); o.c[i]:Show()
    end
    local function line(i,x,y,lw,lh) K.anchor(o.s[i],frame,x,y,lw,lh); o.s[i]:Show() end
    local L,R,B=p.x+inset,w-inset,h-inset
    local step,pt,bt=inset,p.y+inset,inset
    if p.level then pt=math.min(pt,bt); bt=pt end
    corner(1,L,pt,1); corner(2,L,B-r,3); corner(3,R-r,B-r,4); corner(4,R-r,bt,2)
    line(1,L,pt+r,e,B-pt-2*r); line(2,L+r,B-e,R-L-2*r,e); line(3,R-e,bt+r,e,B-bt-2*r)
    if p.level then line(4,L+r,pt,R-L-2*r,e); return end
    if pt>bt then
        -- Janela mais baixa: o contorno sobe pelo lado esquerdo das barras.
        corner(5,step,bt,1)
        line(4,L+r,pt,step+e-round-L-r,e); line(5,step,bt+r,e,pt+e-round-bt-r); line(6,step+r,bt,R-step-2*r,e)
        K.anchor(o.k,frame,step+e-round,pt+e-round,round,round); o.k:SetTexCoord(unpack(K.QUAD[4]))
    else
        -- Janela mais alta (uma linha): o contorno desce até as barras.
        local x=step-2*inset
        corner(5,x-r,pt,2)
        line(4,L+r,pt,x-L-2*r,e); line(5,x-e,pt+r,e,bt+e-round-pt-r); line(6,x-e+round,bt,R-r-x+e-round,e)
        K.anchor(o.k,frame,x-e,bt+e-round,round,round); o.k:SetTexCoord(unpack(K.QUAD[3]))
    end
    o.k:Show()
end
local function paint(o,hex,alpha)
    for _,part in ipairs(o.c) do K.tint(part,hex,alpha) end
    for _,part in ipairs(o.s) do K.tint(part,hex,alpha) end
    K.tint(o.k,hex,alpha)
end
local function union(root,rect,block,t)
    local joined=rect~=nil
    for _,part in ipairs({root.leather,root.edge,root.seam}) do part.SetShown(not joined) end
    local u=root.union
    if not joined then
        if u then
            u.bars.SetShown(false); u.player.SetShown(false); u.fill:Hide(); u.grain:Hide()
            for _,o in ipairs({u.edge,u.seam}) do
                for _,list in ipairs({o.c,o.s}) do for _,part in ipairs(list) do part:Hide() end end
                o.k:Hide()
            end
        end
        return
    end
    local frame,side,w,h=root.frame,block.side,block.width,block.height
    if not u then
        u={bars=K.roundRect(frame,"BACKGROUND",-4),player=K.roundRect(frame,"BACKGROUND",-4),
            fill=K.texture(frame,"BACKGROUND",-3,"fillet"),grain=K.texture(frame,"BACKGROUND",-2,"grain","REPEAT","REPEAT"),edge={},seam={}}
        root.union=u
    end
    local p={x=rect.left-block.left,y=rect.top-block.top}
    p.level=math.abs(p.y)<.9*side/2.02
    local bt,pt=0,p.y
    if p.level then bt=math.min(0,pt); pt=bt end
    local top=math.min(bt,pt)
    local function shade(y) return K.mix(t.cover2,(y-top)/(h-top),t.cover1) end
    local function leather(o,x,y,width,corners)
        o.Place(x,y,width,h-y,.32*side,corners)
        o.Color(shade(y),1,t.cover2,1)
        o.SetShown(true)
        for i=1,4 do o.c[i]:SetShown(corners[i]) end
    end
    leather(u.bars,0,bt,w,{pt>bt,true,false,true})
    leather(u.player,p.x,pt,-p.x+(pt<bt and 0 or 1),{true,pt<bt,true,false})
    local e=side*.056
    contour(u.edge,frame,0,p,w,h,0,e,.32*side,5*e,"ring5_1")
    contour(u.seam,frame,1,p,w,h,4,1,.24*side,.24*side,"ring9_1")
    paint(u.edge,t.metal,1)
    paint(u.seam,t.metalHi or t.metal,.52)
    u.fill:SetShown(not p.level)
    if not p.level then
        local round,low=5*e,pt>bt
        local y=(low and pt or bt)+e-round
        K.anchor(u.fill,frame,low and e-round or -e,y,round,round)
        u.fill:SetTexCoord(low and 0 or 1,low and 1 or 0,0,1)
        K.tint(u.fill,shade(y+round/2),1)
    end
    K.anchor(u.grain,frame,p.x+4,pt+4,-p.x-4,h-pt-8)
    u.grain:SetTexCoord(0,(-p.x-4)/180,0,(h-pt)/180)
    u.grain:Show()
end
function V.Layout(root,rows,count,settings,dock,player)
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
    local gap,pad=side*.08,side*.07
    local tw,th=side*12+11*gap+2*pad,side+2*pad
    local step=th+side*.11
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
    union(root,player and player(block),block,t)
    K.anchor(root.gem,root.frame,w/2-.09*side,h-.24*side,.18*side,.18*side)
    K.vertical(root.gem,t.metalHi or t.metal,1,t.accent or t.metal,1)
    font(ts,root.page)
    root.page:ClearAllPoints()
    root.page:SetPoint("CENTER",root.frame,"BOTTOMLEFT",side*.34,side*.3+th/2)
    for n,row in ipairs(rows) do
        row.frame:SetShown(n<=count)
        K.anchor(row.frame,root.frame,(w-tw)/2,h-.3*side-th-(n-1)*step,tw,th)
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
    root.exit:SetPoint("BOTTOMLEFT",root.frame,"BOTTOMRIGHT",gap,0)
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
    b.key:SetText((icon or grid) and key or "")
    b.count:SetText(count)
    b.seconds:SetText(seconds or "")
    b.glow:SetShown(proc==true or auto==true)
    if icon then
        b.icon:SetTexture(icon)
        b.edge.Color(active and "74ff98" or auto and "ff8675" or b.metal,1)
        K.tint(b.glow,proc and "ffcf45" or "ff5346",1)
    end
end
