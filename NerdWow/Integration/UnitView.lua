local _,addon=...
local U,K={},addon.Window.Kit
addon.UnitView=U

-- Peças comuns às janelas do jogador e do alvo (Tela 1): couro, barras, selo de nível, cores e números.
-- q é a unidade do mockup na escala dos botões: lado do botão / 2,02.
-- Ouro rosé, calha e cristais são os do tema Nerdistórias, o aprovado. Os outros temas usam o anel e o metal deles.
local ROSE={"ffe6d4","eaa785","b8674a","5a2a1c"}
local LIFE={friendly={"5fe0ae","25a37c","0b4a3c"},hostile={"ff6f7e","c42a44","4a0618"},dead={"b4b0ba","6c6874","2c2a32"}}
local POWER={MANA={"a796ff","5a52d6","221f6e"},ENERGY={"f6cf5a","b8861e","4e3404"}}
U.ROSE=ROSE

function U.Bar(parent)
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
-- Couro próprio, retrato, selo e barras. Cada janela acrescenta o que é só dela.
-- pins: quadro do selo de nível. Na janela do alvo ele acompanha o retrato, que muda de altura com a moldura.
function U.Create(root,pinned)
    local v={root=root}
    v.leather=K.roundRect(root,"BACKGROUND",-4)
    v.grain=K.texture(root,"BACKGROUND",-2,"grain","REPEAT","REPEAT")
    v.edge=K.ringRect(root,"BORDER",0,"ring9_1")
    v.seam=K.ringRect(root,"BORDER",1,"ring9_1")
    v.art,v.front=CreateFrame("Frame",nil,root),CreateFrame("Frame",nil,root)
    v.art:SetAllPoints(); v.front:SetAllPoints()
    v.pins=v.front
    if pinned then v.pins=CreateFrame("Frame",nil,v.front); v.pins:SetAllPoints() end
    v.ring=K.texture(v.art,"BACKGROUND",0,"disk")
    v.ringSeam=K.texture(v.art,"BACKGROUND",1,"disk")
    v.back=K.texture(v.art,"BACKGROUND",2,"disk")
    v.portrait=v.art:CreateTexture(nil,"ARTWORK",nil,0)
    v.shade=K.texture(v.art,"ARTWORK",1,"playerShade")
    v.badge={}
    for i=1,4 do v.badge[i]=K.texture(v.pins,"ARTWORK",i-1,"disk") end
    v.level=K.label(v.pins); v.level:SetJustifyH("CENTER"); v.level:SetJustifyV("MIDDLE")
    v.name=K.label(v.front)
    v.health,v.power=U.Bar(v.front),U.Bar(v.front)
    v.probe=K.label(v.front); v.probe:Hide()
    return v
end
function U.Natural(v,ts,text,role)
    local width=ts.line(v.probe,text,role)
    v.probe:Hide()
    return width
end
function U.Outlined(ts,label,role,hex)
    ts.font(label,role,hex)
    label.nerdContrastBg="0b0712"
    label:SetWordWrap(false)
    label:SetShadowColor(0,0,0,1); label:SetShadowOffset(1,-1)
    local path,size=label:GetFont()
    label:SetFont(path,size,"OUTLINE")
end
-- Alturas do corpo e largura mínima das barras. O texto manda.
function U.Metrics(v,ts,block,sizes)
    local q=block.side/2.02
    local g={q=q,pad=.62*q,gap=.2*q,portrait=4.5*q,head=sizes.name*K.NORMAL,
        health=math.max(.92*q,sizes.number*1.35),power=math.max(.5*q,sizes.number*1.25)}
    local compact=U.Natural(v,ts,"888,8 mil","number")
    local percent=U.Natural(v,ts,"100%","number")
    g.least=compact+percent+1.2*q
    -- A medida da amostra usa a fonte sem OUTLINE. Reserve a borda e o arredondamento do cliente.
    percent=percent+math.ceil(sizes.number*.25)+2
    v.textMetrics={compact=compact,percent=percent,digit=U.Natural(v,ts,"8888888888","number")/10,
        separator=U.Natural(v,ts,".","number"),gap=U.Natural(v,ts,"   ","number"),
        slash=U.Natural(v,ts," / ","number"),minus=U.Natural(v,ts,"−","number")}
    return g
end
function U.BarLayout(b,x,y,w,h,q,t,ts,thick)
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
    U.Outlined(ts,b.value,"number","ffffff"); U.Outlined(ts,b.percent,"number",rg[1])
    b.room=w-.6*q
    b.inset=.3*q
    -- Mede somente amostras públicas na região de medida da janela.
    b.textLayout=nil
end
-- Lugar da janela e couro próprio, usado só sem as barras do addon.
function U.Plate(v,g,t,joined)
    v.theme,v.g=t,g
    local w,h,q=g.width,g.height,g.q
    K.anchor(v.root,UIParent,g.left,g.top,w,h)
    for _,part in ipairs({v.leather,v.edge,v.seam}) do part.SetShown(not joined) end
    v.grain:SetShown(not joined)
    if joined then return end
    local r=.32*q*2.02
    v.leather.Place(0,0,w,h,r); v.leather.Color(t.cover1,1,t.cover2,1)
    v.edge.Place(0,0,w,h,r,.056*q*2.02); v.edge.Color(t.metal,1)
    v.seam.Place(4,4,w-8,h-8,r*.75,1); v.seam.Color(t.metalHi or t.metal,.52)
    K.anchor(v.grain,v.root,4,4,w-8,h-8); v.grain:SetTexCoord(0,w/180,0,h/180)
end
function U.Portrait(v,x,y,p,q,t)
    local function disc(texture,grow,hex)
        K.anchor(texture,v.art,x-grow,y-grow,p+2*grow,p+2*grow); K.tint(texture,hex,1)
    end
    disc(v.ring,.2*q,t.metal); disc(v.ringSeam,.07*q,t.seam); disc(v.back,0,"0b0b10")
    v.ring:SetShown(not t.glass); v.ringSeam:SetShown(not t.glass)
    K.anchor(v.portrait,v.art,x,y,p,p); K.anchor(v.shade,v.art,x,y,p,p)
end
-- Selo de nível: costura, metal, costura e o disco na cor do selo.
function U.Badge(v,sx,sy,q,t,ts)
    local s=1.72*q
    local rings={{.23,t.seam},{.17,t.metal},{.07,t.seam}}
    for i,ring in ipairs(rings) do
        local grow=ring[1]*q
        K.anchor(v.badge[i],v.pins,sx-grow,sy-grow,s+2*grow,s+2*grow); K.tint(v.badge[i],ring[2],1)
    end
    K.anchor(v.badge[4],v.pins,sx,sy,s,s)
    K.vertical(v.badge[4],K.mix(t.seal,.78,"ffffff"),1,K.mix(t.seal,.62,"000000"),1)
    U.Outlined(ts,v.level,"name","fff6dc")
    v.level.nerdContrastBg=K.mix(t.seal,.62,"000000")
    K.anchor(v.level,v.pins,sx-.2*q,sy,s+.4*q,s)
end
-- Nome e texto de apoio (classe ou classificação), por cima do couro.
function U.Head(ts,name,note,t)
    ts.font(name,"name",t.ink); ts.font(note,"caption",t.inkSoft)
    name:SetWordWrap(false); note:SetWordWrap(false)
    name:SetShadowColor(0,0,0,.9); name:SetShadowOffset(1,-1)
    note:SetShadowColor(0,0,0,.8); note:SetShadowOffset(1,-1)
end

local function fill(b,colors)
    K.horizontal(b.left,colors[3],1,colors[2],1)
    K.horizontal(b.right,colors[2],1,colors[1],1)
end
-- Mana e energia têm cor no mockup. Os outros recursos partem da cor do jogo, com a mesma luz e a mesma sombra.
function U.PowerColors(token,r,g,b)
    if POWER[token] then return POWER[token] end
    local palette=rawget(_G,"PowerBarColor")
    local color=palette and palette[token] or r and {r=r,g=g,b=b}
    if not color or not color.r then return POWER.MANA end
    local function byte(value) return math.floor(math.max(0,math.min(1,value))*255+.5) end
    local middle=string.format("%02x%02x%02x",byte(color.r),byte(color.g),byte(color.b))
    return {K.mix(middle,.6,"ffffff"),middle,K.mix(middle,.4,"000000")}
end
-- mode: "friendly", "hostile" ou "dead".
function U.Colors(v,mode,desaturated,token,r,g,b)
    local key=mode..tostring(desaturated)..tostring(token)
    if v.colors==key then return end
    v.colors=key
    fill(v.health,LIFE[mode])
    fill(v.power,mode=="dead" and LIFE.dead or U.PowerColors(token,r,g,b))
    v.portrait:SetDesaturated(desaturated==true)
end

-- Números ---------------------------------------------------------------------------------------------------------
function U.Secret(value) return issecretvalue~=nil and issecretvalue(value) end
-- "184,2 mil", como no mockup. O cliente abrevia o número: a vida nunca passa por conta ou comparação daqui.
local format
local function abbreviation()
    if not format then
        local points={}
        for _,step in ipairs({{1e9," bi"},{1e6," mi"},{1e3," mil"}}) do
            points[#points+1]={breakpoint=step[1],abbreviation=step[2],significandDivisor=step[1]/10,fractionDivisor=10,abbreviationIsGlobal=false}
        end
        format={config=CreateAbbreviateConfig(points)}
    end
    return format
end
function U.TextSettings(v,settings,code)
    local prefix=code=="player" and "barTextPlayer" or "barTextTarget"
    local health,power=settings.Read(prefix.."Health") or "both",settings.Read(prefix.."Power") or "both"
    local numbers,position=settings.Read("barTextNumbers") or "short",settings.Read("barTextPosition") or "sides"
    if v.health.format==health and v.power.format==power and v.numbers==numbers and v.position==position then return false end
    v.health.format,v.power.format,v.numbers,v.position=health,power,numbers,position
    return true
end

local function hasPercent(mode) return mode=="both" or mode=="pct" or mode=="cur-max-pct" end
local function hasMax(mode) return mode=="cur-max" or mode=="cur-max-pct" end

-- Só o máximo público serve de estimativa. Sem ele, completo reserva até 19 dígitos.
local function presentation(v,b,maximum,example)
    local mode=example and example.format or b.format or "both"
    local numbers=example and example.numbers or v.numbers
    local m=v.textMetrics
    if mode=="none" or mode=="pct" then return mode,numbers end
    local complete=m.compact
    if numbers=="long" then
        local digits=19
        if not U.Secret(maximum) and type(maximum)=="number" then
            digits=#string.format("%.0f",math.abs(maximum))
        end
        complete=digits*m.digit+math.floor((digits-1)/3)*m.separator
    end
    local function required(fmt,style)
        local amount=style=="long" and complete or m.compact
        local width=amount
        if hasMax(fmt) then width=width+amount+m.slash end
        if fmt=="deficit" then width=width+m.minus end
        if hasPercent(fmt) then width=width+m.percent+m.gap end
        return width
    end
    if required(mode,numbers)>b.room then numbers="short" end
    if required(mode,numbers)>b.room and hasMax(mode) then mode=hasPercent(mode) and "both" or "val" end
    if required(mode,numbers)>b.room then mode="pct" end
    return mode,numbers
end

-- Larguras e âncoras são públicas e pertencem aos FontStrings, nunca ao botão seguro.
local function placeText(v,b,center,usesSidePercent)
    local key=center and "center" or usesSidePercent and "split" or "left"
    if b.textLayout==key then return end
    b.textLayout=key
    b.value:SetText(""); b.percent:SetText("")
    b.value:ClearAllPoints()
    b.value:SetPoint("LEFT",b.frame,"LEFT",b.inset,0)
    b.value:SetJustifyH(center and "CENTER" or "LEFT")
    local reserved=usesSidePercent and v.textMetrics.percent+v.textMetrics.gap or 0
    b.value:SetWidth(math.max(1,b.room-reserved))
    b.percent:ClearAllPoints()
    b.percent:SetPoint("RIGHT",b.frame,"RIGHT",-b.inset,0)
    b.percent:SetWidth(v.textMetrics.percent)
end

local function amount(number,style)
    if style=="long" then return BreakUpLargeNumbers(number) end
    return AbbreviateNumbers(number,abbreviation())
end

-- A composição também fica no cliente: nem a string formatada é concatenada em Lua.
local function barText(v,b,maximum,current,percent,missing,fixture,example)
    local mode,numbers=presentation(v,b,maximum,example)
    local center=(example and example.position or v.position)=="center"
    local paired=hasPercent(mode) and mode~="pct"
    local sidePercent=hasPercent(mode) and not center
    placeText(v,b,center,paired and sidePercent)
    b.value:SetShown(mode~="none" and (mode~="pct" or center))
    b.percent:SetShown(sidePercent)
    if mode=="none" then return end
    if hasPercent(mode) then
        percent=percent()
        if sidePercent then b.percent:SetFormattedText("%.0f%%",percent) end
    end
    if mode=="pct" then
        if center then b.value:SetFormattedText("%.0f%%",percent) end
        return
    end
    if mode=="deficit" then
        b.value:SetFormattedText("−%s",amount(missing(),numbers))
        return
    end
    local value
    if fixture and numbers~="long" and not hasMax(mode) then value=fixture else value=amount(current,numbers) end
    if hasMax(mode) then
        local top=amount(maximum,numbers)
        if center and paired then b.value:SetFormattedText("%s / %s   %.0f%%",value,top,percent)
        else b.value:SetFormattedText("%s / %s",value,top) end
    elseif center and paired then b.value:SetFormattedText("%s   %.0f%%",value,percent)
    else b.value:SetText(value) end
end

function U.Health(v,unit)
    local b=v.health
    local maximum,current=UnitHealthMax(unit),UnitHealth(unit)
    b.status:SetMinMaxValues(0,maximum)
    b.status:SetValue(current)
    barText(v,b,maximum,current,function() return UnitHealthPercent(unit,true,CurveConstants.ScaleTo100) end,
        function() return UnitHealthMissing(unit,true) end)
end
function U.Power(v,unit)
    local b=v.power
    local kind=UnitPowerType(unit)
    local maximum=UnitPowerMax(unit,kind)
    if not U.Secret(maximum) and maximum<=0 then
        b.value:Hide(); b.percent:Hide()
        b.status:SetMinMaxValues(0,1); b.status:SetValue(0)
        return
    end
    local current=UnitPower(unit,kind)
    b.status:SetMinMaxValues(0,maximum)
    b.status:SetValue(current)
    barText(v,b,maximum,current,function() return UnitPowerPercent(unit,kind,false,CurveConstants.ScaleTo100) end,
        function() return UnitPowerMissing(unit,kind,false) end)
end
-- Os exemplos antigos já trazem o texto curto. As cenas de formato trazem valores completos.
function U.Sample(v,sample)
    local example=sample.barText or {format="both",numbers="short",position="sides"}
    for _,key in ipairs({"health","power"}) do
        local b,data=v[key],sample[key]
        b.status:SetMinMaxValues(0,100); b.status:SetValue(data.percent)
        barText(v,b,data.maximum or 100,data.current or data.percent,function() return data.percent end,
            function() return data.missing or 0 end,data.text,example)
    end
end
