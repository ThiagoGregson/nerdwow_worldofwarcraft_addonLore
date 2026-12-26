local _,addon=...
local V,K={},addon.Window.Kit
addon.PlayerView=V

-- Janela do jogador da Tela 1 (.unit--player). q é a unidade do mockup na escala dos botões: lado do botão / 2,02.
-- Ouro rosé, calha e cristais são os do tema Nerdistórias, o aprovado. Os outros temas usam o anel e o metal deles.
local ROSE={"ffe6d4","eaa785","b8674a","5a2a1c"}
local HEALTH={"5fe0ae","25a37c","0b4a3c"}
local DEAD={"b4b0ba","6c6874","2c2a32"}
local POWER={MANA={"a796ff","5a52d6","221f6e"},ENERGY={"f6cf5a","b8861e","4e3404"}}
V.MAX_POINTS=7

local function bar(parent)
    local b={frame=CreateFrame("Frame",nil,parent)}
    b.line=K.roundRect(b.frame,"BACKGROUND",-4)
    b.rim=K.roundRect(b.frame,"BACKGROUND",-3,3)
    b.track=K.roundRect(b.frame,"BACKGROUND",-2,2)
    b.status=CreateFrame("StatusBar",nil,b.frame)
    b.status:SetStatusBarTexture(K.WHITE)
    b.status:EnableMouse(false)
    -- O preenchimento do cliente só dá a medida. O desenho se prende a ele, sem ler o valor protegido.
    local fill=b.status:GetStatusBarTexture()
    fill:SetAlpha(0)
    b.left,b.right=K.texture(b.status,"ARTWORK",1),K.texture(b.status,"ARTWORK",1)
    b.left:SetPoint("TOPLEFT",fill,"TOPLEFT"); b.left:SetPoint("BOTTOMRIGHT",fill,"BOTTOM")
    b.right:SetPoint("TOPLEFT",fill,"TOP"); b.right:SetPoint("BOTTOMRIGHT",fill,"BOTTOMRIGHT")
    b.gloss,b.shade=K.texture(b.status,"ARTWORK",2),K.texture(b.status,"ARTWORK",2)
    b.gloss:SetPoint("TOPLEFT",fill,"TOPLEFT"); b.gloss:SetPoint("TOPRIGHT",fill,"TOPRIGHT")
    b.shade:SetPoint("BOTTOMLEFT",fill,"BOTTOMLEFT"); b.shade:SetPoint("BOTTOMRIGHT",fill,"BOTTOMRIGHT")
    K.vertical(b.gloss,"ffffff",.34,"ffffff",.06); K.vertical(b.shade,"000000",0,"000000",.34)
    b.ticks={}
    for i=1,9 do b.ticks[i]=K.texture(b.status,"ARTWORK",3) end
    b.value,b.percent=K.label(b.status),K.label(b.status)
    for _,label in ipairs({b.value,b.percent}) do label:SetJustifyV("MIDDLE") end
    b.percent:SetJustifyH("RIGHT")
    return b
end
function V.Create(root)
    local v={root=root}
    v.leather=K.roundRect(root,"BACKGROUND",-4)
    v.grain=K.texture(root,"BACKGROUND",-2,"grain","REPEAT","REPEAT")
    v.edge=K.ringRect(root,"BORDER",0,"ring9_1")
    v.seam=K.ringRect(root,"BORDER",1,"ring9_1")
    v.art,v.front=CreateFrame("Frame",nil,root),CreateFrame("Frame",nil,root)
    v.art:SetAllPoints(); v.front:SetAllPoints()
    v.ring=K.texture(v.art,"BACKGROUND",0,"disk")
    v.ringSeam=K.texture(v.art,"BACKGROUND",1,"disk")
    v.back=K.texture(v.art,"BACKGROUND",2,"disk")
    v.portrait=v.art:CreateTexture(nil,"ARTWORK",nil,0)
    v.shade=K.texture(v.art,"ARTWORK",1,"playerShade")
    v.wings=K.texture(v.art,"OVERLAY",0,"playerFrame")
    v.badge={}
    for i=1,4 do v.badge[i]=K.texture(v.front,"ARTWORK",i-1,"disk") end
    v.level=K.label(v.front); v.level:SetJustifyH("CENTER"); v.level:SetJustifyV("MIDDLE")
    v.name,v.class=K.label(v.front),K.label(v.front)
    v.health,v.power=bar(v.front),bar(v.front)
    v.pips={}
    for i=1,V.MAX_POINTS do
        v.pips[i]={off=K.texture(v.front,"ARTWORK",0,"pipOff"),on=K.texture(v.front,"ARTWORK",1,"pipOn")}
    end
    v.probe=K.label(v.front); v.probe:Hide()
    return v
end

local function natural(v,ts,text,role)
    local width=ts.line(v.probe,text,role)
    v.probe:Hide()
    return width
end
-- Medidas da janela à esquerda do bloco. O texto manda: barras, selo e largura crescem com ele, até a borda da tela.
function V.Measure(v,block,sizes,theme,identity,points)
    local ts=K.Typesetter(function() return sizes end)
    local q=block.side/2.02
    local pad,gap=.62*q,.2*q
    local g={q=q,pad=pad,gap=gap,portrait=4.5*q,space=(theme.glass and 1.7 or .5)*q}
    g.head=sizes.name*K.NORMAL
    g.health=math.max(.92*q,sizes.number*1.35)
    g.power=math.max(.5*q,sizes.number*1.25)
    g.pip=points and .62*q or 0
    g.body=g.head+gap+g.health+gap+g.power+(points and gap+g.pip or 0)
    g.nameWidth=natural(v,ts,identity.name,"name")
    g.classWidth=natural(v,ts,identity.class,"caption")
    local least=natural(v,ts,"888,8 mil","number")+natural(v,ts,"100%","number")+1.2*q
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

local function outlined(ts,label,role,hex)
    ts.font(label,role,hex)
    label.nerdContrastBg="0b0712"
    label:SetWordWrap(false)
    label:SetShadowColor(0,0,0,1); label:SetShadowOffset(1,-1)
    local path,size=label:GetFont()
    label:SetFont(path,size,"OUTLINE")
end
local function barLayout(b,x,y,w,h,q,t,ts,thick)
    K.anchor(b.frame,b.frame:GetParent(),x,y,w,h)
    local r=math.min(.34*q,h/2)
    local rg=t.glass and ROSE or {t.metalHi or t.metal,t.metal,t.metal,t.metalLo or t.seam}
    b.line.Place(-1,-1,w+2,h+2,r+1); b.line.Color("000000",.75)
    b.rim.Place(0,0,w,h,r,nil,nil,{.3,.62})
    b.rim.Stops({{0,rg[1],1},{.3,rg[2],1},{.62,rg[3],1},{1,rg[4],1}})
    b.track.Place(thick,thick,w-2*thick,h-2*thick,r-thick,nil,nil,{.55})
    b.track.Stops({{0,"05030a",1},{.55,"1a1026",1},{1,"0c0714",1}})
    -- O recuo lateral mantém o preenchimento reto dentro do canto arredondado.
    local side=thick+.09*q
    local fw,fh=w-2*side,h-2*thick
    K.anchor(b.status,b.frame,side,thick,fw,fh)
    b.gloss:SetHeight(fh*.42); b.shade:SetHeight(fh*.34)
    for i,tick in ipairs(b.ticks) do
        K.anchor(tick,b.status,fw*i/10-.5,0,1,fh)
        K.tint(tick,rg[4],.55)
    end
    outlined(ts,b.value,"number","ffffff"); outlined(ts,b.percent,"number",rg[1])
    b.value:ClearAllPoints(); b.value:SetPoint("LEFT",b.frame,"LEFT",.3*q,0)
    b.percent:ClearAllPoints(); b.percent:SetPoint("RIGHT",b.frame,"RIGHT",-.3*q,0)
end
function V.Layout(v,g,ts,t,joined)
    v.theme,v.g=t,g
    local w,h,q=g.width,g.height,g.q
    K.anchor(v.root,UIParent,g.left,g.top,w,h)
    for _,part in ipairs({v.leather,v.edge,v.seam}) do part.SetShown(not joined) end
    v.grain:SetShown(not joined)
    if not joined then
        local r=.32*q*2.02
        v.leather.Place(0,0,w,h,r); v.leather.Color(t.cover1,1,t.cover2,1)
        v.edge.Place(0,0,w,h,r,.056*q*2.02); v.edge.Color(t.metal,1)
        v.seam.Place(4,4,w-8,h-8,r*.75,1); v.seam.Color(t.metalHi or t.metal,.52)
        K.anchor(v.grain,v.root,4,4,w-8,h-8); v.grain:SetTexCoord(0,w/180,0,h/180)
    end
    local p=g.portrait
    local inner=h-2*g.pad
    local x,y=g.pad,g.pad+(inner-p)/2
    local function disc(texture,grow,hex)
        K.anchor(texture,v.art,x-grow,y-grow,p+2*grow,p+2*grow); K.tint(texture,hex,1)
    end
    disc(v.ring,.2*q,t.metal); disc(v.ringSeam,.07*q,t.seam); disc(v.back,0,"0b0b10")
    v.ring:SetShown(not t.glass); v.ringSeam:SetShown(not t.glass)
    K.anchor(v.portrait,v.art,x,y,p,p); K.anchor(v.shade,v.art,x,y,p,p)
    K.anchor(v.wings,v.art,x-.6535*p,y-.5899*p,2.3087*p,2.3087*p)
    v.wings:SetShown(t.glass==true)
    -- Selo de nível: costura, metal, costura e o disco na cor do selo.
    local s=1.72*q
    local sx,sy=x-.3*q,y+p+.22*q-s
    local rings={{.23,t.seam},{.17,t.metal},{.07,t.seam}}
    for i,ring in ipairs(rings) do
        local grow=ring[1]*q
        K.anchor(v.badge[i],v.front,sx-grow,sy-grow,s+2*grow,s+2*grow); K.tint(v.badge[i],ring[2],1)
    end
    K.anchor(v.badge[4],v.front,sx,sy,s,s)
    K.vertical(v.badge[4],K.mix(t.seal,.78,"ffffff"),1,K.mix(t.seal,.62,"000000"),1)
    outlined(ts,v.level,"name","fff6dc")
    v.level.nerdContrastBg=K.mix(t.seal,.62,"000000")
    K.anchor(v.level,v.front,sx-.2*q,sy,s+.4*q,s)
    -- Nome, classe e barras, por cima das pontas das asas.
    local bx,by,bw=x+p+g.space,g.pad+(inner-g.body)/2,g.bodyWidth
    ts.font(v.name,"name",t.ink); ts.font(v.class,"caption",t.inkSoft)
    v.name:SetWordWrap(false); v.class:SetWordWrap(false)
    v.name:SetShadowColor(0,0,0,.9); v.name:SetShadowOffset(1,-1)
    v.class:SetShadowColor(0,0,0,.8); v.class:SetShadowOffset(1,-1)
    local name=math.min(g.nameWidth,bw)
    K.anchor(v.name,v.front,bx,by,name,g.head)
    g.classRoom=math.max(0,bw-name-.35*q)
    v.class:ClearAllPoints()
    v.class:SetPoint("BOTTOMLEFT",v.name,"BOTTOMRIGHT",.35*q,g.head*.09)
    v.class:SetSize(math.max(1,math.min(g.classWidth,g.classRoom)),select(2,v.class:GetFont())*K.NORMAL)
    by=by+g.head+g.gap
    barLayout(v.health,bx,by,bw,g.health,q,t,ts,.07*q)
    by=by+g.health+g.gap
    barLayout(v.power,bx,by,bw,g.power,q,t,ts,.055*q)
    by=by+g.power+g.gap
    for i,pip in ipairs(v.pips) do
        local px=bx+(i-1)*(.62+.1)*q
        K.anchor(pip.off,v.front,px,by,.62*q,.62*q); K.anchor(pip.on,v.front,px,by,.62*q,.62*q)
    end
    v.colors=nil
end

local function fill(b,colors)
    K.horizontal(b.left,colors[3],1,colors[2],1)
    K.horizontal(b.right,colors[2],1,colors[1],1)
end
-- Mana e energia têm cor no mockup. Os outros recursos partem da cor do jogo, com a mesma luz e a mesma sombra.
function V.PowerColors(token,r,g,b)
    if POWER[token] then return POWER[token] end
    local palette=rawget(_G,"PowerBarColor")
    local color=palette and palette[token] or r and {r=r,g=g,b=b}
    if not color or not color.r then return POWER.MANA end
    local function byte(value) return math.floor(math.max(0,math.min(1,value))*255+.5) end
    local middle=string.format("%02x%02x%02x",byte(color.r),byte(color.g),byte(color.b))
    return {K.mix(middle,.6,"ffffff"),middle,K.mix(middle,.4,"000000")}
end
function V.Colors(v,dead,token,r,g,b)
    local key=tostring(dead)..tostring(token)
    if v.colors==key then return end
    v.colors=key
    fill(v.health,dead and DEAD or HEALTH)
    fill(v.power,dead and DEAD or V.PowerColors(token,r,g,b))
    v.portrait:SetDesaturated(dead==true)
end
-- shown: quantos pontos existem; alpha(i): opacidade do cristal aceso, que pode ser um valor protegido.
function V.Points(v,shown,alpha)
    for i,pip in ipairs(v.pips) do
        local on=i<=shown
        pip.off:SetShown(on); pip.on:SetShown(on)
        if on then pip.on:SetAlpha(alpha(i)) end
    end
end
