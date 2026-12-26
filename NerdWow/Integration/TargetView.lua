local _,addon=...
local V,K,U={},addon.Window.Kit,addon.UnitView
addon.TargetView=V

-- Janela do alvo da Tela 1 (.unit--target): a do jogador espelhada, com o corpo junto das barras e o retrato à direita.
local DEBUFF="e0475a"
local BEADS=48

-- Anel comum do tema Nerdistórias: aro escuro com contas e um fio claro. Os outros temas usam o disco de metal deles.
local function collar(v)
    v.collar=K.ringRect(v.art,"OVERLAY",0,"ring9_1")
    v.thread=K.ringRect(v.art,"OVERLAY",1,"ring13_1")
    v.beads={}
    for i=1,BEADS do v.beads[i]=K.texture(v.art,"BORDER",0,"disk") end
end
-- Ícone, aro e tempo de um efeito. Vale para os botões do cliente e para os exemplos do autoteste.
local function aura(frame,debuff)
    local a={frame=frame,debuff=debuff,icon=K.texture(frame,"ARTWORK",0)}
    a.icon:SetTexCoord(.075,.925,.075,.925)
    a.line=K.ringRect(frame,"ARTWORK",1,"ring3_1")
    a.edge=K.ringRect(frame,"ARTWORK",2,"ring3_1")
    a.time=K.label(frame); a.time:SetJustifyH("CENTER"); a.time:SetJustifyV("TOP")
    return a
end
local function dress(a,g,ts,t)
    local s,q=g.icon,g.q
    a.frame:SetSize(s,s)
    K.anchor(a.icon,a.frame,0,0,s,s)
    a.line.Place(0,0,s,s,.14*s,.12*s); a.line.Color("000000",.6)
    a.edge.Place(0,0,s,s,.14*s,(a.debuff and .095 or .08)*s)
    a.edge.Color(a.debuff and DEBUFF or t.glass and U.ROSE[2] or t.metal,1)
    U.Outlined(ts,a.time,"number","ffffff")
    a.time:ClearAllPoints(); a.time:SetPoint("TOP",a.frame,"BOTTOM",0,-.06*q)
end
-- Efeitos pelo contêiner do cliente para addons (Blizzard_AuraContainer). Ele lê, ordena, filtra e escreve o tempo
-- restante sem que o addon toque em dado protegido, e só trabalha quando algum efeito muda.
local FILTER="HARMFUL|INCLUDE_NAME_PLATE_ONLY"
local GROUPS={{"own",FILTER.."|PLAYER",true},{"other",FILTER,true},{"buffs","HELPFUL",false}}
local function auras(v)
    local container=CreateFrame("AuraContainer",nil,v.strip,"CustomAuraContainerTemplate")
    container:SetPoint("TOPRIGHT")
    container:SetFlowLayoutAnchorPoint("TOPRIGHT")
    container:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Left,AnchorUtil.FlowDirection.Down)
    v.container=container
end
local function groups(v)
    local g=v.g
    for i,group in ipairs(GROUPS) do
        v.container:AddAuraGroup(group[1],group[2],{maxFrameCount=g.columns,
            sortMethod=AuraContainerSortMethod.Expiration,sortDirection=AuraContainerSortDirection.Normal,
            layout={elementSpacing=.2*g.q,groupSpacing=.2*g.q,lineSpacing=g.foot,elementWidth=g.icon,elementHeight=g.icon,layoutIndex=i},
            initializeFrame=function(button)
                -- O cliente cria os botões em lotes, até em combate: cada um nasce com as medidas em vigor.
                local a=aura(button,group[3])
                v.auras[#v.auras+1]=a
                dress(a,v.g,v.typesetter,v.theme)
                button:SetIcon(a.icon)
                button:SetDurationText(a.time)
                button:SetTooltipAnchorPoint("ANCHOR_TOPLEFT")
                -- O clique passa para o quadro do alvo.
                button:SetMouseClickEnabled(false)
            end})
    end
    v.container:SetUnit("target")
    v.grouped=true
end

function V.Create(root)
    local v=U.Create(root)
    collar(v)
    v.name:SetJustifyH("RIGHT")
    v.tag=K.label(v.front); v.tag:SetJustifyH("RIGHT")
    -- Marcador de raide e aviso de chefe de missão: a arte do jogo, no lugar em que ele os põe sobre o retrato.
    v.mark=v.front:CreateTexture(nil,"OVERLAY",nil,2)
    v.mark:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons"); v.mark:Hide()
    v.quest=v.front:CreateTexture(nil,"OVERLAY",nil,2); v.quest:Hide()
    -- Uma linha de efeitos. O que não couber fica recortado.
    v.strip=CreateFrame("Frame",nil,v.front)
    v.strip:SetClipsChildren(true)
    v.auras,v.samples={},{}
    -- Emblema de "Sem alvo", gravado no couro.
    v.empty=CreateFrame("Frame",nil,root)
    v.empty:SetAllPoints()
    v.sight={K.ringRect(v.empty,"ARTWORK",0,"ring9_1"),K.ringRect(v.empty,"ARTWORK",0,"ring4_1")}
    for i=1,4 do v.sight[i+2]=K.texture(v.empty,"ARTWORK",0) end
    v.none=K.label(v.empty); v.none:SetJustifyV("MIDDLE")
    local ok,fault=addon.DiagnosticAPI.Try(auras,v)
    if not ok then
        v.container=nil
        addon.DiagnosticAPI.Record("interface","target_frame_failed",fault,{stage="auras"})
    end
    return v
end

-- Medidas à direita do bloco. A largura não depende do alvo, porque não pode mudar em combate.
function V.Measure(v,block,sizes)
    local ts=K.Typesetter(function() return sizes end)
    local g=U.Metrics(v,ts,block,sizes)
    local q,pad,gap=g.q,g.pad,g.gap
    g.space=.5*q
    -- O tempo sai abaixo do ícone, em parte dentro da margem. O ícone cresce com o texto, para os tempos não se tocarem.
    g.icon=math.max(.74*q,U.Natural(v,ts,"90 m","number")-.1*q)
    g.time=sizes.number*K.NORMAL
    g.foot=g.icon+math.max(0,g.time+.12*q-(pad-.1*q))
    g.body=g.head+gap+g.health+gap+g.power+gap+g.foot
    local want=math.max(9.2*q,g.least)
    local room=UIParent:GetWidth()-block.left-block.width-.49*q-pad-.2*q
    if g.portrait+g.space+want>room then
        want=math.max(g.least,room-g.portrait-g.space)
        g.portrait=math.max(3*q,math.min(g.portrait,room-g.space-want))
    end
    g.bodyWidth=want
    g.columns=math.max(1,math.floor((want+gap)/(g.icon+gap)))
    local inner=math.max(g.portrait,g.body)
    g.width=.49*q+want+g.space+g.portrait+pad
    g.height=inner+2*pad
    g.left=block.left+block.width
    g.top=block.bottom-g.height
    return g,ts
end

function V.Layout(v,g,ts,t,joined)
    U.Plate(v,g,t,joined)
    v.typesetter=ts
    local q,p,bw=g.q,g.portrait,g.bodyWidth
    local inner=g.height-2*g.pad
    local x,y=g.width-g.pad-p,g.pad+(inner-p)/2
    U.Portrait(v,x,y,p,q,t)
    local glass=t.glass==true
    v.collar.SetShown(glass); v.thread.SetShown(glass)
    v.collar.Place(x-.02*q,y-.02*q,p+.04*q,p+.04*q,p/2+.02*q,.25*q); v.collar.Color("0a0910",1)
    v.thread.Place(x+.07*q,y+.07*q,p-.14*q,p-.14*q,p/2-.07*q,.17*q); v.thread.Color("8f8a9c",.35)
    local bead=.2*q
    for i,b in ipairs(v.beads) do
        local angle=2*math.pi*i/BEADS
        K.anchor(b,v.art,x+p/2+math.cos(angle)*p/2-bead/2,y+p/2+math.sin(angle)*p/2-bead/2,bead,bead)
        K.tint(b,"0a0910",1); b:SetShown(glass)
    end
    U.Badge(v,x+p+.3*q-1.72*q,y+p+.22*q-1.72*q,q,t,ts)
    local m=1.6*q
    K.anchor(v.mark,v.front,x+(p-m)/2,math.max(0,y-m*.4),m,m)
    K.anchor(v.quest,v.front,x+(p-m)/2,y+p-m*.8,m,m)
    v.quest:SetAtlas("UI-HUD-UnitFrame-Target-PortraitOn-Boss-Quest",false)
    -- Nome à direita, classificação à esquerda dele, barras e efeitos.
    local bx,by=.49*q,g.pad+(inner-g.body)/2
    U.Head(ts,v.name,v.tag,t)
    g.headTop=by
    v.tag:SetHeight(select(2,v.tag:GetFont())*K.NORMAL)
    v.name:SetHeight(g.head)
    v.name:ClearAllPoints(); v.name:SetPoint("TOPRIGHT",v.front,"TOPLEFT",bx+bw,-by)
    v.tag:ClearAllPoints(); v.tag:SetPoint("BOTTOMRIGHT",v.name,"BOTTOMLEFT",-.35*q,g.head*.09)
    by=by+g.head+g.gap
    U.BarLayout(v.health,bx,by,bw,g.health,q,t,ts,.07*q)
    by=by+g.health+g.gap
    U.BarLayout(v.power,bx,by,bw,g.power,q,t,ts,.055*q)
    by=by+g.power+g.gap
    K.anchor(v.strip,v.front,bx,by,bw,g.icon+g.time+.1*q)
    -- Sem alvo: mira e texto, no centro da janela.
    ts.font(v.none,"italic",t.secondary or t.accent or t.metal,.55)
    v.none:SetWordWrap(false); v.none:SetText("Sem alvo")
    local s,text=2.2*q,U.Natural(v,ts,"Sem alvo","italic")
    local ex,ey=(g.width-s-.4*q-text)/2,(g.height-s)/2
    local k,hair=s/24,math.max(1,1.2*s/24)
    local ink=t.secondary or t.accent or t.metal
    for i,r in ipairs({9,4}) do
        local o=v.sight[i]
        o.Place(ex+(12-r)*k-hair/2,ey+(12-r)*k-hair/2,2*r*k+hair,2*r*k+hair,r*k+hair/2,hair); o.Color(ink,.44)
    end
    for i,l in ipairs({{12,1,0,5},{12,18,0,5},{1,12,5,0},{18,12,5,0}}) do
        local across=l[3]>0
        K.anchor(v.sight[i+2],v.empty,ex+l[1]*k-(across and 0 or hair/2),ey+l[2]*k-(across and hair/2 or 0),
            across and l[3]*k or hair,across and hair or l[4]*k)
        K.tint(v.sight[i+2],ink,.44)
    end
    v.none:ClearAllPoints(); v.none:SetPoint("LEFT",v.empty,"TOPLEFT",ex+s+.4*q,-(ey+s/2))
    v.none:SetSize(text,g.head)
    v.colors=nil
end
-- Medidas novas nos efeitos já criados. Com efeitos protegidos o cliente recusa o acesso aos botões: a chave fica velha
-- e a próxima atualização de lugar tenta de novo.
function V.AuraLayout(v)
    if not v.container then return end
    local g,t=v.g,v.theme
    local key=table.concat({g.q,g.icon,g.columns,g.bodyWidth,g.time,tostring(t.metal)},"|")
    if v.auraKey==key then return end
    v.container:SetFlowLayoutMaximumLineSize(g.bodyWidth)
    if not v.grouped then groups(v)
    else
        for i,group in ipairs(GROUPS) do
            v.container:SetAuraGroupMaxFrameCount(group[1],g.columns)
            v.container:SetAuraGroupLayout(group[1],{elementSpacing=.2*g.q,groupSpacing=.2*g.q,lineSpacing=g.foot,
                elementWidth=g.icon,elementHeight=g.icon,layoutIndex=i})
        end
        for _,a in ipairs(v.auras) do dress(a,g,v.typesetter,t) end
    end
    v.auraKey=key
end
-- Como no quadro do jogo: em inimigo controlado pelo jogo, os debuffs de outros jogadores não aparecem.
function V.Auras(v,everyone)
    if not v.grouped then return end
    if v.everyone~=everyone then
        v.container:SetAuraGroupEnabled("own",not everyone)
        v.container:SetAuraGroupCandidateFilters("other",not everyone and {isFromPlayerOrPlayerPet=false} or nil)
        v.everyone=everyone
    end
    v.container:UpdateAllAuras()
end
function V.AuraSamples(v,list,real)
    if v.container then v.container:SetShown(real==true) end
    local g=v.g
    for i=1,math.max(#list,#v.samples) do
        local data,a=list[i],v.samples[i]
        if data and not a then a=aura(CreateFrame("Frame",nil,v.strip)); v.samples[i]=a end
        a.frame:SetShown(data~=nil and i<=g.columns)
        if data then
            a.debuff=data.debuff==true
            dress(a,g,v.typesetter,v.theme)
            a.icon:SetTexture(data.icon); a.time:SetText(data.text)
            a.frame:ClearAllPoints(); a.frame:SetPoint("TOPRIGHT",v.strip,"TOPRIGHT",-(i-1)*(g.icon+.2*g.q),0)
        end
    end
end

-- O conteúdo e o emblema se alternam em regiões comuns. O quadro protegido não muda, nem em combate.
function V.Present(v,there)
    v.art:SetShown(there); v.front:SetShown(there); v.empty:SetShown(not there)
end
-- O nome pode ser um valor protegido: nesse caso não há medida, e ele ocupa o que a classificação deixar.
function V.Head(v,name,tag)
    local g=v.g
    local gap=.35*g.q
    v.tag:SetWidth(0); v.tag:SetText(tag)
    local note=tag~="" and math.ceil(v.tag:GetUnboundedStringWidth())+1 or 0
    v.name:SetWidth(0); v.name:SetText(name)
    local width=not U.Secret(name) and v.name:GetUnboundedStringWidth() or nil
    if width==nil or U.Secret(width) then width=g.bodyWidth-(note>0 and math.min(note,g.bodyWidth*.4)+gap or 0)
    else width=math.min(math.ceil(width)+1,g.bodyWidth) end
    local room=g.bodyWidth-width-gap
    v.name:SetWidth(width)
    v.tag:SetShown(note>0 and room>=math.min(note,2*g.q))
    v.tag:SetWidth(math.max(1,math.min(note,room)))
end
-- index pode vir protegido. O cliente escolhe a figura na folha dele. Esconder antes evita que o marcador do alvo
-- anterior fique na tela se o cliente recusar o valor.
function V.Mark(v,index)
    v.mark:Hide()
    local there=U.Secret(index) or index~=nil
    if there then v.mark:SetSpriteSheetCell(index,4,4) end
    v.mark:SetShown(there)
end
