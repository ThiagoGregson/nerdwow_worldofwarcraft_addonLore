local _,addon=...
-- Leiaute da janela da Identidade (Componentes-visuais.md). Lua puro: recebe a largura e a altura do UIParent em
-- unidades de UI e devolve as medidas da janela (.cw e .cw-in de Identidade/nerdwow.css) em unidades de UI.
-- Regra de conversão:
--   p  = min(largura/1920, altura/1080)      unidades de UI por px CSS (a tela do mockup tem 1080 px de altura útil);
--   uo = min(largura/p, altura/p·3440/1440)/100  a unidade da página (--u da .screen; vale --uo dentro da janela);
--   u  = max(1,15·uo, 32)                    a unidade de dentro da janela (--u da .cw-in, nunca menor que 32 px).
-- Janela: largura clamp(60uo, 1100, 96uo), altura max(26,8uo, 100% − 15,4uo), topo 1,6uo, centrada.
-- 0.23.0: os 100% são a altura da .screen do mockup (proporção 3440/1440), não a do monitor: em 16:9 a janela tem a
-- altura da Tela 2, não a da tela inteira. Ela fica centrada no espaço livre entre 1,6uo do alto e 1,6uo acima do
-- HUD (hudTop: distância do alto da tela ao topo do HUD, em unidades de UI; sem ele, o lugar do HUD no mockup,
-- 12,2uo acima da base). Se o espaço for menor que a janela, ela encolhe até caber.
local Layout={}
addon.WindowLayout=Layout
local function valid(value) return type(value)=="number" and value==value and value>0 and value<math.huge end
function Layout.Units(width,height)
    if not valid(width) or not valid(height) then return nil end
    local p=math.min(width/1920,height/1080)
    local cssWidth,cssHeight=width/p,height/p
    local uo=math.min(cssWidth,cssHeight*3440/1440)/100
    local u=math.max(1.15*uo,32)
    return {p=p,cssWidth=cssWidth,cssHeight=cssHeight,uo=uo*p,u=u*p,uoCss=uo,uCss=u}
end
-- Retângulo da janela e das partes fixas, em unidades de UI. x e top são a distância do canto superior esquerdo da tela.
function Layout.Window(width,height,hudTop)
    local units=Layout.Units(width,height)
    if not units then return nil end
    local p,uo,u=units.p,units.uoCss,units.uCss
    local w=math.max(60*uo,math.min(1100,96*uo))
    local stage=math.min(units.cssHeight,uo*100*1440/3440)
    local h=math.max(26.8*uo,stage-15.4*uo)
    local hud=units.cssHeight-12.2*uo
    if valid(hudTop) then hud=math.max(units.cssHeight*.5,math.min(units.cssHeight,hudTop/p)) end
    local free=hud-1.6*uo-1.6*uo
    -- Nunca maior que a tela: sobra ao menos a cantoneira (0,35uo) de cada lado.
    w=math.min(w,units.cssWidth-2*.6*uo)
    -- O HUD manda: a janela nunca o cobre (piso de 12uo só para telas absurdamente baixas).
    h=math.max(math.min(h,free),12*uo)
    h=math.min(h,units.cssHeight-2.2*uo)
    local top=math.max(.6*uo,1.6*uo+math.max(0,(free-h)/2))
    if top+h>units.cssHeight-.6*uo then top=math.max(.6*uo,units.cssHeight-.6*uo-h) end
    local L={scale=p,p=p,uo=uo*p,u=u*p,width=w*p,height=h*p,top=top*p,x=(units.cssWidth-w)/2*p,
        screenWidth=width,screenHeight=height,px=p,hudTop=hud*p}
    -- .cw: aro de metal (padding .3uo, raio 1uo) e cantoneiras de 2,6uo a −0,35uo.
    L.rim,L.radius=.3*uo*p,1*uo*p
    L.corner,L.cornerOffset=2.6*uo*p,.35*uo*p
    -- .cw-in: raio .72uo; costura a .32u, raio .5u, fio de max(1px, .045u).
    L.innerRadius=.72*uo*p
    L.seamInset,L.seamRadius,L.seamWidth=.32*u*p,.5*u*p,math.max(1,.045*u)*p
    -- Borda iridescente do Nerdistórias (.cw::before, padding .2uo) e estrelas de 2,4uo a −1uo.
    L.band,L.star,L.starOffset=.2*uo*p,2.4*uo*p,1*uo*p
    -- .cw-head: padding .6uo 1.2u .55uo 1.1u, espaço .7u; brasão 2,6uo (Nerdistórias: 4,9uo de largura com margens
    -- −.3uo −.3uo −.3uo −.5uo); busca de 14u.
    L.headTop,L.headRight,L.headBottom,L.headLeft=.6*uo*p,1.2*u*p,.55*uo*p,1.1*u*p
    L.headGap,L.crest,L.crestWide,L.search=.7*u*p,2.6*uo*p,4.9*uo*p,14*u*p
    -- .cw-body: índice com largura max(12.4uo, 9.8u) e padding .8u .6u .8u .75u; páginas com padding .9u 1.3u 1.1u.
    L.nav=math.max(12.4*uo,9.8*u)*p
    L.navTop,L.navRight,L.navBottom,L.navLeft=.8*u*p,.6*u*p,.8*u*p,.75*u*p
    L.pageTop,L.pageSide,L.pageBottom=.9*u*p,1.3*u*p,1.1*u*p
    -- .cw-foot: padding .5uo 1.2u.
    L.footY,L.footX=.5*uo*p,1.2*u*p
    return L
end

-- 0.55.0 (Roadmap 3.12, "Janelas lembram onde estavam"): estado das janelas no perfil (campo winState), em texto
-- compacto e só com valores simples. Formato: "id:chave=valor,chave=valor;id2:..." com valor "s" + texto (bytes fora de
-- [%w _%-%.@/] em %XX), "n" + número ou "b1"/"b0". Nada do texto é executado; o que foge do formato invalida o campo
-- inteiro (Settings recusa e mantém o anterior). Limites: 16 janelas, 16 chaves por janela, texto de até 128 bytes.
Layout.STATE_LIMITS={windows=16,keys=16,text=128}
local function identifier(value) return type(value)=="string" and value:match("^[%a][%w_]*$")~=nil and #value<=32 end
local function escape(value) return (value:gsub("[^%w _%-%.@/]",function(c) return string.format("%%%02X",c:byte()) end)) end
local function encodeValue(value)
    if type(value)=="boolean" then return value and "b1" or "b0" end
    if type(value)=="number" and value==value and math.abs(value)<1e9 then
        if value==math.floor(value) then return "n"..string.format("%d",value) end
        return "n"..string.format("%.4f",value):gsub("0+$","")
    end
    if type(value)=="string" and #value<=Layout.STATE_LIMITS.text then return "s"..escape(value) end
    return nil
end
local function decodeValue(raw)
    local kind,body=raw:sub(1,1),raw:sub(2)
    if kind=="b" and (body=="1" or body=="0") then return body=="1" end
    if kind=="n" and body:match("^%-?%d+%.?%d*$") then local n=tonumber(body); if n and math.abs(n)<1e9 then return n end end
    if kind=="s" and not body:find("[^%w _%-%.@/%%]") then
        local bad=false
        local text=body:gsub("%%(..)",function(hex) local n=tonumber(hex,16); if not n or not hex:match("^%x%x$") then bad=true; return "" end; return string.char(n) end)
        if not bad and #text<=Layout.STATE_LIMITS.text then return text end
    end
    return nil
end
-- Texto do campo a partir de { [id] = { chave = valor } }; chaves e valores fora do formato ficam de fora.
function Layout.EncodeState(map)
    local ids={}
    for id,entry in pairs(type(map)=="table" and map or {}) do if identifier(id) and type(entry)=="table" then ids[#ids+1]=id end end
    table.sort(ids)
    local parts={}
    for i=1,math.min(#ids,Layout.STATE_LIMITS.windows) do
        local id=ids[i]
        local keys={}
        for key in pairs(map[id]) do if identifier(key) then keys[#keys+1]=key end end
        table.sort(keys)
        local pairsOut={}
        for j=1,#keys do
            local raw=#pairsOut<Layout.STATE_LIMITS.keys and encodeValue(map[id][keys[j]])
            if raw then pairsOut[#pairsOut+1]=keys[j].."="..raw end
        end
        if #pairsOut>0 then parts[#parts+1]=id..":"..table.concat(pairsOut,",") end
    end
    return table.concat(parts,";")
end
-- Leitura: { [id] = { chave = valor } } ou nil e "state_invalid".
function Layout.DecodeState(text)
    if text=="" then return {} end
    if type(text)~="string" or #text>4000 then return nil,"state_invalid" end
    local map,windows={},0
    for part in (text..";"):gmatch("([^;]*);") do
        local id,body=part:match("^([%a][%w_]*):(.+)$")
        if not id or not identifier(id) or map[id] then return nil,"state_invalid" end
        windows=windows+1
        if windows>Layout.STATE_LIMITS.windows then return nil,"state_invalid" end
        local entry,keys={},0
        for item in (body..","):gmatch("([^,]*),") do
            local key,raw=item:match("^([%a][%w_]*)=(.+)$")
            local value=raw and decodeValue(raw)
            if not key or not identifier(key) or value==nil or entry[key]~=nil then return nil,"state_invalid" end
            keys=keys+1
            if keys>Layout.STATE_LIMITS.keys then return nil,"state_invalid" end
            entry[key]=value
        end
        map[id]=entry
    end
    return map
end
