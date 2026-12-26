local _,addon=...
local V,K,U={},addon.Window.Kit,addon.UnitView
addon.PlayerView=V

-- Janela do jogador da Tela 1 (.unit--player). As peças comuns com o alvo ficam em UnitView.
V.MAX_POINTS=7

function V.Create(root)
    local v=U.Create(root)
    v.wings=K.texture(v.art,"OVERLAY",0,"playerFrame")
    v.class=K.label(v.front)
    v.pips={}
    for i=1,V.MAX_POINTS do
        v.pips[i]={off=K.texture(v.front,"ARTWORK",0,"pipOff"),on=K.texture(v.front,"ARTWORK",1,"pipOn"),
            charge=K.texture(v.front,"ARTWORK",-1,"pipCharged")}
        v.pips[i].charge:Hide()
    end
    return v
end

-- Medidas da janela à esquerda do bloco. O texto manda: barras, selo e largura crescem com ele, até a borda da tela.
function V.Measure(v,block,sizes,theme,identity,points,chargeSlots)
    local ts=K.Typesetter(function() return sizes end)
    local g=U.Metrics(v,ts,block,sizes)
    local q,pad,gap,least=g.q,g.pad,g.gap,g.least
    g.space=(theme.glass and 1.7 or .5)*q
    g.pip=points and .62*q or 0
    g.chargeSlots=chargeSlots
    g.body=g.head+gap+g.health+gap+g.power+(points and gap+g.pip or 0)
    g.nameWidth=U.Natural(v,ts,identity.name,"name")
    g.classWidth=U.Natural(v,ts,identity.class,"caption")
    local want=math.max(9.2*q,least,g.nameWidth+.35*q+g.classWidth)
    local room=block.left-.49*q-pad-.2*q
    if g.portrait+g.space+want>room then
        want=math.max(least,room-g.portrait-g.space)
        g.portrait=math.max(3*q,math.min(g.portrait,room-g.space-want))
    end
    g.bodyWidth=want
    local inner=math.max(g.portrait,g.body)
    g.width=pad+g.portrait+g.space+want+.49*q
    g.height=inner+2*pad
    g.left=block.left-g.width
    g.top=block.bottom-g.height
    return g,ts
end

function V.Layout(v,g,ts,t,joined)
    U.Plate(v,g,t,joined)
    local q,p=g.q,g.portrait
    local inner=g.height-2*g.pad
    local x,y=g.pad,g.pad+(inner-p)/2
    U.Portrait(v,x,y,p,q,t)
    K.anchor(v.wings,v.art,x-.6535*p,y-.5899*p,2.3087*p,2.3087*p)
    v.wings:SetShown(t.glass==true)
    U.Badge(v,x-.3*q,y+p+.22*q-1.72*q,q,t,ts)
    -- Nome, classe e barras, por cima das pontas das asas.
    local bx,by,bw=x+p+g.space,g.pad+(inner-g.body)/2,g.bodyWidth
    U.Head(ts,v.name,v.class,t)
    local name=math.min(g.nameWidth,bw)
    K.anchor(v.name,v.front,bx,by,name,g.head)
    g.classRoom=math.max(0,bw-name-.35*q)
    v.class:ClearAllPoints()
    v.class:SetPoint("BOTTOMLEFT",v.name,"BOTTOMRIGHT",.35*q,g.head*.09)
    v.class:SetSize(math.max(1,math.min(g.classWidth,g.classRoom)),select(2,v.class:GetFont())*K.NORMAL)
    by=by+g.head+g.gap
    U.BarLayout(v.health,bx,by,bw,g.health,q,t,ts,.07*q)
    by=by+g.health+g.gap
    U.BarLayout(v.power,bx,by,bw,g.power,q,t,ts,.055*q)
    by=by+g.power+g.gap
    v.chargedStyle=t.glass==true and g.chargeSlots==true
    local spacing=v.chargedStyle and .9 or .72
    for i,pip in ipairs(v.pips) do
        local px=bx+(i-1)*spacing*q
        K.anchor(pip.charge,v.front,px-.08*q,by-.08*q,.78*q,.78*q)
        K.anchor(pip.off,v.front,px,by,.62*q,.62*q); K.anchor(pip.on,v.front,px,by,.62*q,.62*q)
    end
    v.colors=nil
end

-- shown: quantos pontos existem; alpha(i): opacidade do cristal aceso, que pode ser um valor protegido.
function V.Points(v,shown,alpha,charged)
    for i,pip in ipairs(v.pips) do
        local on=i<=shown
        pip.off:SetShown(on); pip.on:SetShown(on)
        pip.charge:SetShown(on and v.chargedStyle and charged~=nil and charged[i]==true)
        if on then pip.on:SetAlpha(alpha(i)) end
    end
end
