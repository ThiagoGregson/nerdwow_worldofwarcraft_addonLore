local _,addon=...
-- Desenho da barra de posturas e do contorno do bloco quando ela existe (03_BarraPosturas-v1, lugar A).
-- O contorno muda quando o mascote surge ou morre e quando o jogador entra num veículo, inclusive em combate. Por isso
-- há um quadro de arte pronto para cada situação, medido fora de combate. O driver seguro mostra um deles por vez.
local V,K=addon.ActionView,addon.Window.Kit
V.SHAPES={"none","solo","both"}
local STEPS=5

local function stroke(frame,sub,ring)
    local o={corner={},hollow={},line={}}
    for i=1,STEPS+3 do o.corner[i]=K.texture(frame,"BORDER",sub,"ring9_1") end
    for i=1,STEPS-1 do o.hollow[i]=K.texture(frame,"BORDER",sub,ring) end
    for i=1,2*STEPS+2 do o.line[i]=K.texture(frame,"BORDER",sub) end
    return o
end
-- Traço completo da silhueta, da esquerda para a direita. steps são degraus vizinhos {l,r,t} com alturas diferentes.
local function trace(o,frame,steps,h,inset,e,r,round,hex,alpha)
    local used={corner=0,hollow=0,line=0}
    local function take(kind,x,y,width,height,quad)
        used[kind]=used[kind]+1
        local part=o[kind][used[kind]]
        K.anchor(part,frame,x,y,width,height)
        if quad then part:SetTexCoord(unpack(K.QUAD[quad])) end
        K.tint(part,hex,alpha)
        part:Show()
    end
    local function corner(x,y,quad) take("corner",x,y,r,r,quad) end
    local function hollow(x,y,quad) take("hollow",x,y,round,round,quad) end
    local function line(x,y,width,height) take("line",x,y,width,height) end
    local first,last=steps[1],steps[#steps]
    local L,R,B=first.l+inset,last.r-inset,h-inset
    corner(L,first.t+inset,1); corner(R-r,last.t+inset,2); corner(L,B-r,3); corner(R-r,B-r,4)
    line(L,first.t+inset+r,e,B-first.t-inset-2*r)
    line(R-e,last.t+inset+r,e,B-last.t-inset-2*r)
    line(L+r,B-e,R-L-2*r,e)
    local x=L+r
    for i,step in ipairs(steps) do
        local y,after=step.t+inset,steps[i+1]
        if not after then
            line(x,y,R-r-x,e)
        elseif after.t<step.t then
            local at,high=step.r+inset,after.t+inset
            line(x,y,at+e-round-x,e); hollow(at+e-round,y+e-round,4)
            line(at,high+r,e,y+e-round-high-r); corner(at,high,1)
            x=at+r
        else
            local at,low=step.r-inset-e,after.t+inset
            line(x,y,at+e-r-x,e); corner(at+e-r,y,2)
            line(at,y+r,e,low+e-round-y-r); hollow(at,low+e-round,3)
            x=at+round
        end
    end
    for kind,parts in pairs(o) do
        for i=used[kind]+1,#parts do parts[i]:Hide() end
    end
end
-- Degraus da silhueta a partir das peças que a formam. Diferença de altura em que as duas curvas não cabem deixa de
-- existir: os topos se igualam no mais alto.
function V.Steps(pieces,least)
    local marks={}
    for _,p in ipairs(pieces) do marks[#marks+1]=p.l; marks[#marks+1]=p.r end
    table.sort(marks)
    local steps={}
    for i=1,#marks-1 do
        local l,r=marks[i],marks[i+1]
        if r-l>.5 then
            local top=math.huge
            for _,p in ipairs(pieces) do if p.l<=(l+r)/2 and p.r>=(l+r)/2 then top=math.min(top,p.t) end end
            steps[#steps+1]={l=steps[#steps] and steps[#steps].r or l,r=r,t=top}
        end
    end
    local changed=true
    while changed do
        changed=false
        for i=#steps,2,-1 do
            local a,b=steps[i-1],steps[i]
            if math.abs(a.t-b.t)<least then
                a.r,a.t=b.r,math.min(a.t,b.t)
                table.remove(steps,i)
                changed=true
            end
        end
    end
    return steps
end
function V.StanceTab(view,root)
    view.shapes={}
    for _,name in ipairs(V.SHAPES) do
        local host=CreateFrame("Frame",nil,root,"SecureHandlerStateTemplate")
        host:SetAllPoints(root)
        -- No nível da raiz: as bandejas ficam por cima.
        host:SetFrameLevel(root:GetFrameLevel())
        host:Hide()
        local art=V.Canvas(host)
        local shape={host=host,art=art,leather={},grain={},fill={},
            edge=stroke(art,0,"ring5_1"),seam=stroke(art,1,"ring9_1"),gem=K.texture(art,"OVERLAY",1)}
        for i=1,STEPS do
            shape.leather[i]=K.roundRect(art,"BACKGROUND",-4)
            shape.grain[i]=K.texture(art,"BACKGROUND",-2,"grain","REPEAT","REPEAT")
        end
        for i=1,STEPS-1 do shape.fill[i]=K.texture(art,"BACKGROUND",-3,"fillet") end
        shape.gem:SetRotation(math.pi/4)
        view.shapes[name]=shape
    end
end
local function paint(shape,steps,side,w,h,t)
    local frame=shape.art
    local e,r=side*.056,.32*side
    local round=5*e
    local top=h
    for _,step in ipairs(steps) do top=math.min(top,step.t) end
    local function shade(y) return K.mix(t.cover2,(y-top)/(h-top),t.cover1) end
    for i=1,STEPS do
        local step=steps[i]
        shape.leather[i].SetShown(step~=nil)
        shape.grain[i]:SetShown(step~=nil)
        if step then
            local before,after=steps[i-1],steps[i+1]
            local left,right=before~=nil and before.t<step.t,after~=nil and after.t<step.t
            -- Um pixel por baixo do vizinho mais alto, para não abrir fresta entre os couros.
            local from,to=step.l-(left and 1 or 0),step.r+(right and 1 or 0)
            local round={not left,not right,before==nil,after==nil}
            shape.leather[i].Place(from,step.t,to-from,h-step.t,r,round)
            -- SetShown acende os quatro cantos, e Place não os refaz quando as medidas são as mesmas.
            for k=1,4 do shape.leather[i].c[k]:SetShown(round[k]) end
            shape.leather[i].Color(shade(step.t),1,t.cover2,1)
            from,to=step.l+(left and 0 or 4),step.r-(right and 0 or 4)
            K.anchor(shape.grain[i],frame,from,step.t+4,to-from,h-step.t-8)
            shape.grain[i]:SetTexCoord(from/180,to/180,step.t/180,(h-8)/180)
        end
    end
    for i,fill in ipairs(shape.fill) do
        local step,after=steps[i],steps[i+1]
        fill:SetShown(after~=nil)
        if after then
            local rises=after.t<step.t
            local y=math.max(step.t,after.t)+e-round
            K.anchor(fill,frame,rises and step.r+e-round or step.r-e,y,round,round)
            if rises then fill:SetTexCoord(0,1,0,1) else fill:SetTexCoord(1,0,0,1) end
            K.tint(fill,shade(y+round/2),1)
        end
    end
    trace(shape.edge,frame,steps,h,0,e,r,round,t.metal,1)
    trace(shape.seam,frame,steps,h,4,1,.24*side,.24*side,t.metalHi or t.metal,.52)
    K.anchor(shape.gem,frame,w/2-.09*side,h-.24*side,.18*side,.18*side)
    K.vertical(shape.gem,t.metalHi or t.metal,1,t.accent or t.metal,1)
end
-- own e other são as janelas do jogador e do alvo encostadas no bloco, em coordenadas da tela.
function V.StanceLayout(view,root,block,own,other,t,ts)
    local stance,pet=block.stance,block.pet
    local side,w,h=block.side,block.width,block.height
    local base={{l=0,r=w,t=0}}
    if own then base[2]={l=own.left-block.left,r=0,t=own.top-block.top} end
    if other then base[#base+1]={l=w,r=other.left+other.width-block.left,t=other.top-block.top} end
    local function pieces(...)
        local list={unpack(base)}
        for _,p in ipairs({...}) do list[#list+1]=p end
        return list
    end
    local function tab(l,r) return {l=l,r=r,t=stance.top} end
    local shapes={none=pieces(),solo=pieces(tab(0,stance.alone))}
    shapes.both=pet and pieces(tab(0,stance.joined and w or stance.right),tab(pet.left,w)) or shapes.solo
    -- Altura em que cabem as duas curvas do degrau, a de fora e a de dentro.
    local least=(.32+.28-.056)*side
    for name,shape in pairs(view.shapes) do
        shape.steps=V.Steps(shapes[name],least)
        paint(shape,shape.steps,side,w,h,t)
    end
    K.anchor(view.tab,root.frame,stance.left,stance.top,stance.right-stance.left,-stance.top)
    V.SmallRow(view,stance,stance.inset,t,ts,V.StanceButtonLayout)
end
-- Ativa: moldura clara e barra branca embaixo. Indisponível: sem cor, escura e cortada por um traço.
function V.StanceButton(b)
    V.Mark(b)
    b.barShade=K.texture(b.face,"ARTWORK",3)
    b.bar=K.texture(b.face,"ARTWORK",4)
    b.slashShade=K.texture(b.face,"ARTWORK",-3)
    b.slash=K.texture(b.face,"ARTWORK",-2)
    K.tint(b.barShade,"000000",1); K.tint(b.bar,"ffffff",1)
    K.tint(b.slashShade,"000000",1); K.tint(b.slash,"cfc8d8",1)
    -- Do canto superior esquerdo ao inferior direito.
    b.slashShade:SetRotation(-math.pi/4); b.slash:SetRotation(-math.pi/4)
    V.StanceState(b,false,false)
end
function V.StanceButtonLayout(b,s,t)
    local px=1/UIParent:GetEffectiveScale()
    V.MarkLayout(b,s,t)
    local height=math.max(3*px,.09*s)
    local y=s*1.02-height
    K.anchor(b.bar,b.frame,.18*s,y,.64*s,height)
    K.anchor(b.barShade,b.frame,.18*s-px,y-px,.64*s+2*px,height+2*px)
    local length=1.2*s
    for _,item in ipairs({{b.slash,2*px},{b.slashShade,4*px}}) do
        item[1]:ClearAllPoints()
        item[1]:SetPoint("CENTER",b.frame,"CENTER")
        item[1]:SetSize(length,item[2])
    end
    b.keyMax=s-3
    -- A recarga ocupa a base do botão: o alto é da tecla.
    for _,label in ipairs({b.seconds,b.cd:GetCountdownFontString()}) do
        local path,size=label:GetFont()
        label:SetFont(path,math.max(size,.42*s),"OUTLINE")
        label:ClearAllPoints()
        label:SetPoint("BOTTOM",b.frame,"BOTTOM",0,.06*s)
    end
end
function V.StanceState(b,active,blocked)
    V.MarkState(b,active)
    b.bar:SetShown(active==true); b.barShade:SetShown(active==true)
    b.slash:SetShown(blocked==true); b.slashShade:SetShown(blocked==true)
    b.icon:SetDesaturated(blocked==true)
    local light=blocked and .5 or 1
    b.icon:SetVertexColor(light,light,light)
end
