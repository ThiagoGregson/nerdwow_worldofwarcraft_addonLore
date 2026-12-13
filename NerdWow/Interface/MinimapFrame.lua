local _,addon=...
-- Minimapa redesenhado (Roadmap 3.5, Dev/Minimapa.md): regras puras, sem frames nem API do jogo.
-- Desenho: .mmap de Identidade/tela-1-jogo.html (nerdwow.css .mmap*, nerdwow.js buildMinimap). Medidas em u do mockup.
local M={}
addon.MinimapFrame=M

-- Medidas do mockup (u): disco 7,4u; faixa do alto com 1,2u a mais que o disco e .1u de respiro; botões de 1,08u (o do
-- NerdWow tem 1,2u); vão de .42u entre faixa, disco e relógio; aro a .34u do disco; peças da borda a .17u do disco.
M.DISC=7.4
M.HEAD_EXTRA=1.2
M.HEAD_PAD=.1
M.BUTTON=1.08
M.ADDON_BUTTON=1.2
M.GAP=.42
M.RIM=.34
M.ORBIT=.17
M.CLOCK_PAD_X=.55
M.CLOCK_PAD_Y=.08
M.ZONE_FONT=.46
M.CLOCK_FONT=.44
M.COORDS_FONT=.34
M.TOP=.9
M.RIGHT=1.4
M.SIZE_MIN,M.SIZE_MAX=70,150
-- Peças da borda: ângulo do mockup (0° = norte, sentido horário).
M.ANGLES={zoomIn=126,zoomOut=150,mail=306,compartment=332}

-- Cor do nome da zona: a mesma regra de Minimap_Update (Blizzard_Minimap/Mainline/Minimap.lua, 12.1.7.71423). O tipo
-- "combat" não tem cor própria no texto (só na dica): fica na cor normal, como no jogo.
M.TERRITORY={sanctuary={.41,.8,.94},arena={1,.1,.1},friendly={.1,1,.1},hostile={1,.1,.1},contested={1,.7,0}}
M.NORMAL={1,.82,0}
function M.ZoneColor(pvpType,normal)
    local color=type(pvpType)=="string" and M.TERRITORY[pvpType] or nil
    return color or normal or M.NORMAL
end
-- Linha do território na dica (Minimap_SetTooltip): rótulo e cor. kind = GlobalString a formatar com a facção.
M.TERRITORY_TIP={sanctuary={"SANCTUARY_TERRITORY",{.41,.8,.94}},arena={"FREE_FOR_ALL_TERRITORY",{1,.1,.1}},
    friendly={"FACTION_CONTROLLED_TERRITORY",{.1,1,.1},true},hostile={"FACTION_CONTROLLED_TERRITORY",{1,.1,.1},true},
    contested={"CONTESTED_TERRITORY",{1,.7,0}},combat={"COMBAT_ZONE",{1,.1,.1}}}

function M.Clamp(value,low,high) return math.max(low,math.min(high,value)) end
local function number(value) return type(value)=="number" and value==value and value>-math.huge and value<math.huge end

-- Coordenadas do jogador (MinimapPlayerCoordsMixin:OnUpdate): x, y de 0 a 1 do mapa; nil (instância, sem mapa ou
-- valor secreto) vira o traço. formats = { tenths = MINIMAP_PLAYER_COORDS, integer = MINIMAP_PLAYER_COORDS_INTEGER }.
M.NO_COORDS="—"
function M.Coords(x,y,tenths,formats)
    if not number(x) or not number(y) or x<0 or x>1 or y<0 or y>1 then return M.NO_COORDS end
    formats=formats or {}
    if tenths then
        local ok,text=pcall(string.format,formats.tenths or "%.1f, %.1f",x*100,y*100)
        return ok and text or M.NO_COORDS
    end
    local ok,text=pcall(string.format,formats.integer or "%d, %d",math.floor(x*100+.5),math.floor(y*100+.5))
    return ok and text or M.NO_COORDS
end

-- Ângulo do mockup (0° = norte, sentido horário) → deslocamento a partir do centro (x à direita, y para cima).
function M.Orbit(angle,radius)
    local a=math.rad(angle)
    return math.sin(a)*radius,math.cos(a)*radius
end
-- Ângulo do botão do NerdWow (minimapAngle: 0° = leste, anti-horário, Minimap/Button.lua) no sentido do mockup.
function M.FromMath(angle) return (90-(angle or 0))%360 end

-- Medidas da peça em unidades de UI. u: unidade do mockup; size: tamanho do disco em % (70 a 150); show: elementos
-- ligados {zone, tracking, calendar, clock}; text: Tamanho do texto em fração (1 = 100%). Devolve o disco (d), a
-- faixa, o relógio e a caixa inteira (width, height), com y medido do alto da caixa.
function M.Layout(u,size,show,text)
    show=show or {}
    text=M.Clamp(tonumber(text) or 1,.5,2)
    size=M.Clamp(tonumber(size) or 100,M.SIZE_MIN,M.SIZE_MAX)/100
    local d=M.DISC*u*size
    local button=M.BUTTON*u
    local head=(show.zone~=false or show.tracking~=false or show.calendar~=false)
    local headW=d+M.HEAD_EXTRA*u
    local headH=head and (math.max(button,M.ZONE_FONT*u*text*1.5)+2*M.HEAD_PAD*u) or 0
    local clockH=show.clock~=false and (M.CLOCK_FONT*u*text*1.3+2*M.CLOCK_PAD_Y*u) or 0
    local width=math.max(headW,d+2*(M.ORBIT+M.ADDON_BUTTON/2)*u)
    local discTop=head and headH+M.GAP*u or M.RIM*u+M.ORBIT*u
    local clockTop=discTop+d+M.GAP*u
    local height=clockH>0 and clockTop+clockH or discTop+d+(M.RIM+M.ORBIT)*u
    return {u=u,d=d,size=size,width=width,height=height,center=width/2,
        head={shown=head,width=headW,height=headH,top=0,left=(width-headW)/2,button=button,pad=M.HEAD_PAD*u},
        disc={top=discTop,left=(width-d)/2,radius=d/2,orbit=d/2+M.ORBIT*u,rim=d+2*M.RIM*u,button=button,addon=M.ADDON_BUTTON*u},
        clock={shown=clockH>0,top=clockTop,height=clockH,padX=M.CLOCK_PAD_X*u},
        fonts={zone=M.ZONE_FONT*u*text,clock=M.CLOCK_FONT*u*text,coords=M.COORDS_FONT*u*text}}
end
-- Lugar padrão (como o .mmap): no alto, a .9u do topo e 1,4u da borda direita. Origem no alto à esquerda.
function M.Bounds(width,height,u,size,show,text)
    local L=M.Layout(u,size,show,text)
    return {left=width-M.RIGHT*u-L.width,top=M.TOP*u,width=L.width,height=L.height}
end

-- Zoom: os níveis do próprio jogo (Minimap:GetZoomLevels(), 0 = mais longe). Devolve o nível pedido dentro dos limites.
function M.Zoom(current,levels,delta)
    levels=math.max(1,math.floor(tonumber(levels) or 1))
    current=math.floor(tonumber(current) or 0)
    return M.Clamp(current+(delta or 0),0,levels-1)
end
-- "Zoom ao entrar": "keep" mantém o do jogo; "0".."N" escolhe o nível (limitado aos níveis do cliente).
function M.EnterZoom(choice,levels)
    if choice==nil or choice=="keep" then return nil end
    local level=tonumber(choice)
    if not level then return nil end
    return M.Zoom(level,levels,0)
end

-- Rótulo do minimapa (o aria-label do .mmap-view): zona, zoom e o que há por perto. nearby: nomes (vinhetas no
-- minimapa: raros, tesouros, eventos), sem jogadores.
function M.Label(zone,level,levels,nearby)
    local parts={"Minimapa de "..(zone and zone~="" and zone or "local desconhecido")}
    if number(level) and number(levels) and levels>0 then parts[#parts]=parts[#parts]..", zoom "..(level+1).." de "..levels end
    local seen,list={},{}
    for _,name in ipairs(nearby or {}) do
        if type(name)=="string" and name~="" and not seen[name] and #list<4 then seen[name]=true; list[#list+1]=name end
    end
    local text=parts[1].."."
    text=text..(#list>0 and " Perto: "..table.concat(list,", ").."." or " Nada rastreado por perto.")
    return text.." Roda do mouse e os botões + e − mudam o zoom; clique no mapa faz um sinal."
end

-- Sinal (MINIMAP_PING): x, y em fração do tamanho do minimapa (como Minimap_SetPing das versões antigas). Devolve o
-- deslocamento em unidades do disco, ou nil fora do círculo ou com valor ilegível (secreto).
function M.Ping(x,y,diameter)
    if not number(x) or not number(y) or not number(diameter) or diameter<=0 then return nil end
    local dx,dy=x*diameter,y*diameter
    if math.sqrt(dx*dx+dy*dy)>diameter/2 then return nil end
    return dx,dy
end
-- 0.26.1: o sinal chega por Minimap:GetPingPosition() (o MINIMAP_PING é restrito na 12.1.7). A posição vem em fração
-- do mapa, como o antigo Minimap_SetPing; um valor maior que 1 é lido como unidades do Minimap (size, 198 no Retail).
function M.PingFraction(x,y,size)
    if not number(x) or not number(y) then return nil end
    if (math.abs(x)>1 or math.abs(y)>1) and number(size) and size>0 then return x/size,y/size end
    return x,y
end

-- 0.26.1: terreno do Minimap visível no disco (Dev/Minimapa.md). m = { visible, alpha (efetivo), strata e level atuais,
-- nativeStrata e nativeLevel (do MinimapCluster), ground (C_Minimap.GetDrawGroundTextures), hybrid e canvas (HybridMinimap
-- e o mapa dele visíveis), renderScale (escala efetiva da última volta de zoom) e scale (escala efetiva agora) }.
-- O jogo não deixa um addon ler a cor dos pixels: o que se mede são as condições em que o terreno é desenhado.
-- Devolve ok e a lista dos motivos.
function M.Terrain(m)
    local why={}
    if type(m)~="table" then return false,{"sem medida"} end
    if m.visible~=true then why[#why+1]="Minimap escondido" end
    if not number(m.alpha) or m.alpha<.99 then why[#why+1]="Minimap transparente ("..tostring(m.alpha)..")" end
    if m.nativeStrata and m.strata~=m.nativeStrata then why[#why+1]="estrato "..tostring(m.strata).." (o nativo é "..tostring(m.nativeStrata)..")" end
    if m.nativeLevel and m.level~=m.nativeLevel then why[#why+1]="nível "..tostring(m.level).." (o nativo é "..tostring(m.nativeLevel)..")" end
    if m.ground~=true and not (m.hybrid==true and m.canvas==true) then why[#why+1]="terreno desligado (GetDrawGroundTextures falso, sem HybridMinimap)" end
    if not number(m.renderScale) or not number(m.scale) or math.abs(m.renderScale-m.scale)>1e-4 then
        why[#why+1]="camada do terreno sem refazer depois da escala (de "..tostring(m.renderScale).." para "..tostring(m.scale)..")"
    end
    return #why==0,why
end

-- Ondas do sinal (.mmap-ping): duas ondas de 1,5 s (a segunda .25 s depois) e o ponto. t em segundos desde o sinal.
M.PING_LIFE=1.75
function M.PingWave(t,delay)
    local k=(t-(delay or 0))/1.5
    if k<0 or k>1 then return nil end
    -- cubic-bezier(.2,.7,.3,1) aproximado por saída rápida: 1-(1-k)^3.
    local e=1-(1-k)^3
    return .15+(1.35-.15)*e,1-e
end

-- Dia do mês para o ícone do calendário e o texto da dica.
function M.Day(date) return type(date)=="table" and tonumber(date.monthDay or date.day) or nil end

-- Relógio com formato escolhido (GameTime_GetFormattedTime de Blizzard_FrameXMLUtil/GameTimeUtil.lua sem AM/PM).
-- mode: "24" ou "12"; formats = { h24 = TIMEMANAGER_TICKER_24HOUR, h12 = TIMEMANAGER_TICKER_12HOUR }.
function M.ClockText(hour,minute,mode,formats)
    hour,minute=tonumber(hour),tonumber(minute)
    if not hour or not minute then return nil end
    formats=formats or {}
    if mode=="24" then
        local ok,text=pcall(string.format,formats.h24 or "%02d:%02d",hour,minute)
        return ok and text or nil
    end
    local h=hour%24
    if h==0 then h=12 elseif h>12 then h=h-12 end
    local ok,text=pcall(string.format,formats.h12 or "%d:%02d",h,minute)
    return ok and text or nil
end
