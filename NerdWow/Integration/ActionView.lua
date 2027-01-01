local _,addon=...
local V,K={},addon.Window.Kit
addon.ActionView=V

local function plate(view,frame)
    view.leather=K.roundRect(frame,"BACKGROUND",-4)
    view.edge=K.ringRect(frame,"BORDER",0,"ring9_1")
end
-- Quadro comum só para o desenho do suporte, no nível dele e abaixo das linhas. O jogo ignora SetAlpha em textura com
-- degradê (couro e pedra): o esmaecer usa o alfa deste quadro, que vale para tudo o que está dentro.
function V.Canvas(frame)
    local art=CreateFrame("Frame",nil,frame)
    art:SetAllPoints(frame)
    art:SetFrameLevel(frame:GetFrameLevel())
    art:EnableMouse(false)
    return art
end
local canvas=V.Canvas
function V.Dock(view)
    view.art=canvas(view.frame)
    plate(view,view.art)
    view.grain=K.texture(view.art,"BACKGROUND",-2,"grain","REPEAT","REPEAT")
    view.seam=K.ringRect(view.art,"BORDER",1,"ring9_1")
    view.gem=K.texture(view.art,"OVERLAY",1)
    view.gem:SetRotation(math.pi/4)
    -- O número da página tem quadro próprio: com uma linha fixa, ele continua visível.
    view.sign=CreateFrame("Frame",nil,view.frame)
    view.sign:SetAllPoints(view.frame)
    view.sign:EnableMouse(false)
    view.page=K.label(view.sign)
end
function V.Tray(row)
    plate(row,row.frame)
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
    b.face=face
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
-- Linha Mascote: medidas comuns às barras de mascote e de posturas. O texto da tecla mantém o piso de leitura. O botão
-- cresce antes de o texto encolher e, com a escala reduzida, para no menor tamanho em que a tecla cabe. Sem teclas, o
-- limite é a área de clique.
local function small(sizes,unit,settings)
    local click=sizes.body*addon.Typography.CLICK
    local floor=settings.Read("petRowKeys") and sizes.number*2.1 or click
    local wanted=math.max(1.42*unit,sizes.number*2.1,click)*settings.Read("petRowScale")/100
    return {side=math.max(wanted,floor),floor=floor,stopped=wanted<floor,
        custom=settings.Read("petRowScale")~=100 or settings.Read("petRowGap")~=100,
        gap=.14*unit*settings.Read("petRowGap")/100,pad=.12*unit,unit=unit}
end
local function tray(base,count)
    local width=count*base.side+(count-1)*base.gap+2*base.pad
    return {side=base.side,gap=base.gap,pad=base.pad,unit=base.unit,count=count,
        width=width,height=base.side+2*base.pad,span=width+base.unit}
end
-- Aba das posturas à esquerda e a do mascote à direita, alinhadas às bandejas das linhas. A largura conta as duas mesmo
-- sem mascote à mostra: ele pode surgir em combate, e nada pode mudar de lugar nessa hora.
local SPACE,MERGE,SNAP=1.1,1.9,.9
local function crown(block,base,pet,stances,limit)
    local side,unit=block.side,base.unit
    local margin=side*1.24
    local count=(pet and 10 or 0)+stances
    local function need()
        local width=margin
        if pet then width=width+tray(base,10).width end
        if stances>0 then width=width+tray(base,stances).width end
        return width+(pet and stances>0 and SPACE*unit or pet and unit or 0)
    end
    -- Tela estreita: cedem primeiro os intervalos, depois os botões até o piso de leitura, sem gravar o ajuste.
    local over=need()-math.max(block.width,limit)
    if over>0 and (stances>0 or base.custom) then
        local gaps=count-(pet and 1 or 0)-(stances>0 and 1 or 0)
        local cut=gaps>0 and math.min(base.gap,over/gaps) or 0
        base.gap=base.gap-cut
        over=over-cut*gaps
        if over>0 then base.side=math.max(base.floor,base.side-over/count) end
    end
    local w=math.max(block.width,need())
    local top
    if pet then
        block.pet=tray(base,10)
        -- .52u entre a bandeja e o alto das barras, .5u até a borda de cima da aba.
        top=-(1.02*unit+block.pet.height)
        block.pet.left,block.pet.right,block.pet.top=(w-block.pet.span)/2,(w+block.pet.span)/2,top
    end
    if stances>0 then
        local own=tray(base,stances)
        block.stance=own
        own.left,own.inset,own.top=0,margin/2,-(1.02*unit+own.height)
        own.right=own.inset+own.width+.5*unit
        own.alone=w-own.right<SNAP*unit and w or own.right
        if pet then
            block.pet.left,block.pet.right=w-margin/2-block.pet.width-.5*unit,w
            block.pet.span=w-block.pet.left
            own.joined=block.pet.left-own.right<MERGE*unit
        end
    end
    block.width=w
end
-- Medidas do bloco, também usadas pelas janelas do jogador e do alvo quando as barras estão desligadas.
-- stances: quantas posturas o personagem tem agora, ou 0 com a barra oculta.
function V.Block(count,settings,dock,stances)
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
    local block={rows=layouts,side=side,width=w,height=h,top=bottom-h,bottom=bottom}
    if settings.Read("actionBarsEnabled") then
        local pet=settings.Read("petBar")=="on"
        stances=stances or 0
        -- Só linhas bem reduzidas ficam mais estreitas que as abas. Nesse caso o bloco cresce até contê-las.
        if pet or stances>0 then
            local base=small(sizes,side/2.02,settings)
            block.stopped=base.stopped and base.floor or nil
            crown(block,base,pet,stances,available+margin)
        end
    end
    block.left=(width-block.width)/2
    return block,sizes
end
-- Contorno único do bloco com as janelas do jogador, à esquerda, e do alvo, à direita (Tela 1). Tudo em coordenadas da
-- raiz das barras. left e right trazem a borda externa (x), o topo (y) e level, quando o topo é o mesmo das barras.
-- gap é o vão no alto das barras onde a aba de mascote ou a tampa completa o traço (V.PetLayout).
local function contour(o,frame,sub,w,h,bars,left,right,inset,e,r,round,ring,gap)
    if not o.c then
        o.c,o.s,o.k={},{},K.texture(frame,"BORDER",sub,ring)
        for i=1,6 do o.c[i]=K.texture(frame,"BORDER",sub,"ring9_1") end
        for i=1,10 do o.s[i]=K.texture(frame,"BORDER",sub) end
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
    local function top(x,y,lw)
        if not gap then line(x,y,lw,e); return end
        local from,to=gap.left+inset+e-round,gap.right-inset-e+round
        line(x,y,from-x,e); line(to,y,x+lw-to,e)
    end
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
            top(x,bt,w-inset-r-x); line(w-inset-e,bt+r,e,rt+e-round-bt-r)
            corner(w-inset-r,bt,2); hollow(o.k2,w-inset-e,rt+e-round,3)
            x=w-inset-e+round
        else
            top(x,bt,w+inset+e-round-x); line(w+inset,rt+r,e,bt+e-round-rt-r)
            corner(w+inset,rt,1); hollow(o.k2,w+inset+e-round,bt+e-round,4)
            x=w+inset+r
        end
    end
    if right and not right.level then line(x,rt,R-r-x,e) else top(x,rt,R-r-x) end
end
local function paint(o,hex,alpha)
    for _,part in ipairs(o.c) do K.tint(part,hex,alpha) end
    for _,part in ipairs(o.s) do K.tint(part,hex,alpha) end
    K.tint(o.k,hex,alpha); K.tint(o.k2,hex,alpha)
end
local function union(root,own,other,block,t,pet)
    local joined=own~=nil or other~=nil or pet~=nil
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
    local frame,side,w,h=root.art,block.side,block.width,block.height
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
    contour(u.edge,frame,0,w,h,bt,left,right,0,e,.32*side,5*e,"ring5_1",pet)
    contour(u.seam,frame,1,w,h,bt,left,right,4,1,.24*side,.24*side,"ring9_1",pet)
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
    return bt,shade(bt)
end

-- Barra de mascote na aba de cima (Tela 1). A aba e a tampa são quadros irmãos, medidos fora de combate. O driver
-- seguro mostra um ou outro: a silhueta muda sem mover nem redimensionar nada durante a luta.
local function tabEdge(o,frame,sub,w,h,inset,e,r,round,ring)
    if not o.c then
        o.c,o.s,o.k={},{},K.texture(frame,"BORDER",sub,ring)
        o.k2=K.texture(frame,"BORDER",sub,ring)
        for i=1,2 do o.c[i]=K.texture(frame,"BORDER",sub,"ring9_1") end
        for i=1,3 do o.s[i]=K.texture(frame,"BORDER",sub) end
    end
    local foot=h+inset+e-round
    K.anchor(o.c[1],frame,inset,inset,r,r); o.c[1]:SetTexCoord(unpack(K.QUAD[1]))
    K.anchor(o.c[2],frame,w-inset-r,inset,r,r); o.c[2]:SetTexCoord(unpack(K.QUAD[2]))
    K.anchor(o.s[1],frame,inset+r,inset,w-2*inset-2*r,e)
    K.anchor(o.s[2],frame,inset,inset+r,e,foot-inset-r)
    K.anchor(o.s[3],frame,w-inset-e,inset+r,e,foot-inset-r)
    K.anchor(o.k,frame,inset+e-round,foot,round,round); o.k:SetTexCoord(unpack(K.QUAD[4]))
    K.anchor(o.k2,frame,w-inset-e,foot,round,round); o.k2:SetTexCoord(unpack(K.QUAD[3]))
end
function V.PetTab(view)
    view.art,view.lidArt=canvas(view.tab),canvas(view.lid)
    local frame=view.art
    view.leather=K.roundRect(frame,"BACKGROUND",-4)
    view.grain=K.texture(frame,"BACKGROUND",-2,"grain","REPEAT","REPEAT")
    view.fill={K.texture(frame,"BACKGROUND",-3,"fillet"),K.texture(frame,"BACKGROUND",-3,"fillet")}
    view.edge,view.seam={},{}
    view.lidEdge,view.lidSeam=K.texture(view.lidArt,"BORDER",0),K.texture(view.lidArt,"BORDER",1)
end
function V.PetLayout(view,root,pet,t,ts,bt,foot)
    local side,e=root.side,root.side*.056
    local w,h=pet.span,bt-pet.top
    local round,seam=5*e,.24*side
    K.anchor(view.tab,root.frame,pet.left,pet.top,w,h)
    view.leather.Place(0,0,w,h+1,.32*side,{true,true,false,false})
    view.leather.Color(t.cover1,1,foot,1)
    K.anchor(view.grain,view.tab,4,4,w-8,h-4)
    view.grain:SetTexCoord(0,w/180,0,h/180)
    for i,fill in ipairs(view.fill) do
        K.anchor(fill,view.tab,i==1 and e-round or w-e,h+e-round,round,round)
        if i==1 then fill:SetTexCoord(0,1,0,1) else fill:SetTexCoord(1,0,0,1) end
        K.tint(fill,foot,1)
    end
    tabEdge(view.edge,view.art,0,w,h,0,e,.32*side,round,"ring5_1")
    tabEdge(view.seam,view.art,1,w,h,4,1,seam,seam,"ring9_1")
    paint(view.edge,t.metal,1)
    paint(view.seam,t.metalHi or t.metal,.52)
    -- A tampa cobre exatamente o vão deixado por contour.
    local from,to=pet.left+e-round,pet.right-e+round
    K.anchor(view.lid,root.frame,from,bt,to-from,5)
    K.anchor(view.lidEdge,view.lid,0,0,to-from,e)
    local inner=pet.left+5-seam-from
    K.anchor(view.lidSeam,view.lid,inner,4,to-from-2*inner,1)
    K.tint(view.lidEdge,t.metal,1)
    K.tint(view.lidSeam,t.metalHi or t.metal,.52)
    V.SmallRow(view,pet,.5*pet.unit,t,ts,V.PetButtonLayout)
end
-- Bandeja e botões das barras de mascote e de posturas dentro da aba delas.
function V.SmallRow(view,pet,x,t,ts,finish)
    local row,side=view.row,pet.unit*2.02
    K.anchor(row.frame,view.tab,x,.5*pet.unit,pet.width,pet.height)
    row.leather.Place(0,0,pet.width,pet.height,.16*side)
    row.leather.Color("090711",1,"20172b",1)
    row.edge.Place(0,0,pet.width,pet.height,.16*side,1)
    row.edge.Color(t.metal,.55)
    for i,b in ipairs(row.buttons) do
        b.frame:SetShown(i<=pet.count)
        if i<=pet.count then
            K.anchor(b.frame,row.frame,pet.pad+(i-1)*(pet.side+pet.gap),pet.pad,pet.side,pet.side)
            V.ButtonLayout(b,pet.side,t,ts)
            finish(b,pet.side,t)
        end
    end
end
-- Pontilhado da ação automática e aro claro do modo escolhido. Só texturas e um quadro sem proteção: podem mudar em combate.
-- Moldura clara do escolhido, comum a mascote e posturas.
function V.Mark(b)
    b.on=K.ringRect(b.face,"ARTWORK",2,"ring3_1")
    b.inner={}
    for i=1,4 do b.inner[i]=K.texture(b.face,"ARTWORK",0) end
    V.MarkState(b,false)
end
function V.MarkLayout(b,s,t)
    b.on.Place(0,0,s,s,.21*s,.07*s)
    b.on.Color(t.metalHi or t.metal,1)
    local glow,deep=t.accent or t.metal,.25*s
    K.anchor(b.inner[1],b.frame,.055*s,.055*s,.89*s,deep); K.vertical(b.inner[1],glow,.7,glow,0)
    K.anchor(b.inner[2],b.frame,.055*s,.945*s-deep,.89*s,deep); K.vertical(b.inner[2],glow,0,glow,.7)
    K.anchor(b.inner[3],b.frame,.055*s,.055*s,deep,.89*s); K.horizontal(b.inner[3],glow,.7,glow,0)
    K.anchor(b.inner[4],b.frame,.945*s-deep,.055*s,deep,.89*s); K.horizontal(b.inner[4],glow,0,glow,.7)
end
function V.MarkState(b,active)
    b.on.SetShown(active==true)
    for _,part in ipairs(b.inner) do part:SetShown(active==true) end
end
function V.PetButton(b)
    b.auto=CreateFrame("Frame",nil,b.face)
    b.auto:SetAllPoints()
    b.auto:Hide()
    b.autoDashes={}
    for i=1,16 do b.autoDashes[i]=K.texture(b.auto,"OVERLAY",2) end
    b.pulse=b.auto:CreateAnimationGroup()
    b.pulse:SetLooping("BOUNCE")
    local fade=b.pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(.9); fade:SetToAlpha(.35); fade:SetDuration(1.2)
    fade:SetSmoothing("IN_OUT")
    V.Mark(b)
end
function V.PetButtonLayout(b,s,t)
    local thick=math.max(1/UIParent:GetEffectiveScale(),.06*s)
    local out,length=.05*s,.16*s
    local step=(s+2*out-length)/4
    local color=K.mix(t.accent or t.metal,.85,"ffffff")
    for i,dash in ipairs(b.autoDashes) do
        local at,sideOf=(i-1)%4*step+step/2,math.floor((i-1)/4)
        if sideOf<2 then K.anchor(dash,b.frame,at-out,sideOf==0 and -out or s+out-thick,length,thick)
        else K.anchor(dash,b.frame,sideOf==2 and -out or s+out-thick,at-out,thick,length) end
        K.tint(dash,color,1)
    end
    b.keyMax=s-3
    V.MarkLayout(b,s,t)
end
function V.PetState(b,active,auto,still)
    V.MarkState(b,active)
    b.auto:SetShown(auto==true)
    if auto and not still then
        if not b.pulse:IsPlaying() then b.pulse:Play() end
    else
        b.pulse:Stop()
        b.auto:SetAlpha(.9)
    end
end
function V.Layout(root,rows,count,settings,dock,player,target)
    local block,sizes=V.Block(count,settings,dock,root.stance and root.stance.count)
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
    local own=player and player(block)
    local pet=root.pet and block.pet or nil
    local stance=root.stance and block.stance or nil
    -- Com posturas, o contorno inteiro vem de StanceView, em quadros prontos que o driver seguro alterna.
    for _,part in ipairs({root.grain,root.gem}) do part:SetShown(not stance) end
    if root.pet then root.pet.art:SetShown(not stance); root.pet.lidArt:SetShown(not stance) end
    if stance then
        union(root,nil,nil,block,t,nil)
        for _,part in ipairs({root.leather,root.edge,root.seam}) do part.SetShown(false) end
        if pet then V.PetLayout(root.pet,root,pet,t,ts,0,t.cover1) end
        V.StanceLayout(root.stance,root,block,own,other,t,ts)
    else
        local bt,foot=union(root,own,other,block,t,pet)
        if pet then V.PetLayout(root.pet,root,pet,t,ts,bt,foot) end
    end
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
    if b.keyMax then
        -- Tecla longa termina em reticências. A dica do botão mostra a tecla inteira.
        b.key:SetWidth(0)
        b.cut=b.key:GetStringWidth()>b.keyMax
        if b.cut then b.key:SetWidth(b.keyMax) end
    end
    b.count:SetText(count)
    b.seconds:SetText(seconds or "")
    b.glow:SetShown(proc==true or auto==true)
    if icon then
        b.icon:SetTexture(icon)
        b.edge.Color(active and "74ff98" or auto and "ff8675" or b.metal,1)
        K.tint(b.glow,proc and "ffcf45" or "ff5346",1)
    end
end
