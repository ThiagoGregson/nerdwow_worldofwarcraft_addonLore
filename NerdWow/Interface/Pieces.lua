local _, addon = ...
-- Registro de peças da interface (Peças-e-Perfis.md). Módulo puro: não conhece frames nem o cliente.
-- Cada peça se registra uma vez com identificador, capítulo, âncora, posição padrão e o que pode
-- mudar. A posição é guardada como deslocamento em unidades de 1% da altura do UIParent, a partir
-- do lugar padrão: o mesmo valor vale em 16:9, 21:9 e 32:9. O eixo y cresce para cima, como no jogo.
-- Retângulos aqui usam origem no canto superior esquerdo do UIParent (left, top, width, height).
-- SIZE_LIMIT (0.55.0): maior largura guardada, em unidades de 1% da altura (32:9 tem ~356 de largura). Desde a 0.86.0
-- vale também para x: em 21:9 a tela tem ~239 unidades, e o limite de 100 devolvia ao padrão uma janela arrastada para o
-- outro lado.
local Pieces = { GRID = 1, LIMIT = 100, SIZE_LIMIT = 400 }
addon.Pieces = Pieces

-- Priorize a coluna da peça, alternando abaixo/acima da âncora. Em colunas
-- lotadas, a borda de cada obstáculo oferece outra coluna possível.
function Pieces.EditLabel(used,x,y,w,h,width,height,gap)
    local function column(left)
        left=math.max(0,math.min(left,width-w))
        local start=math.max(0,math.min(y,height-h))
        for i=0,2*math.ceil(height/(h+gap)) do
            local top=start+(i%2==1 and 1 or -1)*math.ceil(i/2)*(h+gap)
            if top>=0 and top+h<=height then
                local free=true
                for _,r in ipairs(used) do
                    if left<r.left+r.width+gap and left+w+gap>r.left
                        and top<r.top+r.height+gap and top+h+gap>r.top then free=false; break end
                end
                if free then return {left=left,top=top,width=w,height=h} end
            end
        end
    end
    local rect=column(x)
    for _,r in ipairs(used) do
        if rect then break end
        rect=column(r.left+r.width+gap) or column(r.left-w-gap)
    end
    if not rect then error("edit_label_space") end
    used[#used+1]=rect
    return rect
end

local specs, order = {}, {}
local ANCHORS = { TOPLEFT = { 0, 0 }, TOP = { .5, 0 }, TOPRIGHT = { 1, 0 }, LEFT = { 0, .5 }, CENTER = { .5, .5 },
    RIGHT = { 1, .5 }, BOTTOMLEFT = { 0, 1 }, BOTTOM = { .5, 1 }, BOTTOMRIGHT = { 1, 1 } }

local function finite(value) return type(value) == "number" and value == value and math.abs(value) ~= math.huge end
local function identifier(value) return type(value) == "string" and value:match("^[%a][%w_]*$") ~= nil end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
local function filled(map)
    for _ in pairs(map) do return true end
    return false
end
local function flag(value, default)
    if value == nil then return default end
    return value == true
end

-- spec = { id, title, chapter, anchor, bounds(width, height, typography) -> retângulo padrão,
--   area(width, height, typography) -> limites {left, top, right, bottom} (opcional; padrão: a tela),
--   window (padrão desligado): janela. A área só dá o lugar e o tamanho padrão; o que o jogador moveu ou redimensionou
--   vale na tela inteira, por cima do que estiver ali (ADR-020),
--   movable, scalable, fades, hideable, pair, mirror, x, y, scale, alpha, shown,
--   resizable (0.55.0, padrão desligado), minSize(width, height, typography) -> {width, height} mínimo usável (opcional;
--   padrão: 60% do retângulo padrão) }
function Pieces.Register(spec)
    if type(spec) ~= "table" or not identifier(spec.id) or type(spec.title) ~= "string" or spec.title == ""
        or not identifier(spec.chapter) or not ANCHORS[spec.anchor] or type(spec.bounds) ~= "function"
        or spec.area ~= nil and type(spec.area) ~= "function"
        or spec.minSize ~= nil and type(spec.minSize) ~= "function" then return nil, "invalid_piece" end
    if specs[spec.id] then return nil, "duplicate_piece" end
    if spec.pair ~= nil and (not identifier(spec.pair) or spec.pair == spec.id) then return nil, "invalid_piece_pair" end
    for _, key in ipairs({ "x", "y", "scale", "alpha" }) do
        if spec[key] ~= nil and not finite(spec[key]) then return nil, "invalid_piece" end
    end
    if spec.scale and (spec.scale < .5 or spec.scale > 2) or spec.alpha and (spec.alpha < 0 or spec.alpha > 1) then
        return nil, "invalid_piece"
    end
    local value = copy(spec)
    value.movable, value.scalable = flag(spec.movable, true), flag(spec.scalable, true)
    value.fades, value.hideable, value.mirror = flag(spec.fades, true), flag(spec.hideable, false), flag(spec.mirror, false)
    value.x, value.y, value.scale, value.alpha = spec.x or 0, spec.y or 0, spec.scale or 1, spec.alpha or 1
    value.shown = flag(spec.shown, true)
    value.resizable = flag(spec.resizable, false)
    value.window = flag(spec.window, false)
    specs[spec.id] = value; order[#order + 1] = spec.id
    return true
end
function Pieces.Get(id) return copy(specs[id]) end
-- 0.55.0: mínimo usável como fração do retângulo padrão (bounds) — para o campo minSize das peças redimensionáveis.
function Pieces.Least(bounds, fw, fh)
    return function(width, height, typography)
        local b = bounds(width, height, typography)
        return { width = b.width * fw, height = b.height * fh }
    end
end
function Pieces.List()
    local result = {}
    for _, id in ipairs(order) do result[#result + 1] = copy(specs[id]) end
    return result
end
-- Parceira de uma peça, só quando as duas se declaram mutuamente.
function Pieces.Partner(id)
    local spec = specs[id]
    local other = spec and spec.pair and specs[spec.pair]
    if other and other.pair == id then return spec.pair end
end

-- Camada de posições de um perfil: { [id] = { x, y, scale, alpha, shown, w, h } }, só o que difere do padrão.
-- w e h (0.55.0): tamanho escolhido pelo jogador, em unidades de 1% da altura do UIParent, antes da escala da peça.
-- Valores fora do formato são descartados campo a campo; peças ainda não registradas são preservadas
-- (um perfil salvo numa versão mais nova não perde as peças que esta não conhece).
function Pieces.Clean(layout)
    local result = {}
    if type(layout) ~= "table" then return result end
    for id, entry in pairs(layout) do
        if identifier(id) and type(entry) == "table" then
            local clean = {}
            if finite(entry.x) and math.abs(entry.x) <= Pieces.SIZE_LIMIT then clean.x = entry.x end
            if finite(entry.y) and math.abs(entry.y) <= Pieces.LIMIT then clean.y = entry.y end
            if finite(entry.scale) and entry.scale >= .5 and entry.scale <= 2 then clean.scale = entry.scale end
            if finite(entry.alpha) and entry.alpha >= 0 and entry.alpha <= 1 then clean.alpha = entry.alpha end
            if type(entry.shown) == "boolean" then clean.shown = entry.shown end
            if finite(entry.w) and entry.w >= 1 and entry.w <= Pieces.SIZE_LIMIT then clean.w = entry.w end
            if finite(entry.h) and entry.h >= 1 and entry.h <= Pieces.LIMIT then clean.h = entry.h end
            if filled(clean) then result[id] = clean end
        end
    end
    return result
end

-- Valores efetivos de uma peça: padrão, camada do perfil e os ajustes gerais do capítulo Geral
-- (general.scale e general.alpha em porcentagem). Peça fixa ignora deslocamento e escala.
function Pieces.Resolve(id, layout, general)
    local spec = specs[id]
    if not spec then return nil end
    local entry = type(layout) == "table" and type(layout[id]) == "table" and layout[id] or {}
    general = general or {}
    local scale = (finite(entry.scale) and entry.scale or spec.scale) * (finite(general.scale) and general.scale / 100 or 1)
    local alpha = (finite(entry.alpha) and entry.alpha or spec.alpha) * (finite(general.alpha) and general.alpha / 100 or 1)
    local shown = spec.shown
    if spec.hideable and type(entry.shown) == "boolean" then shown = entry.shown end
    return {
        x = spec.movable and (finite(entry.x) and entry.x or spec.x) or 0,
        y = spec.movable and (finite(entry.y) and entry.y or spec.y) or 0,
        scale = spec.scalable and scale or 1,
        alpha = spec.fades and math.max(0, math.min(1, alpha)) or 1,
        shown = shown,
    }
end

local function area(spec, width, height, typography)
    local limit = spec.area and spec.area(width, height, typography) or nil
    local left, top = limit and limit.left or 0, limit and limit.top or 0
    local right, bottom = limit and limit.right or width, limit and limit.bottom or height
    return math.max(0, left), math.max(0, top), math.min(width, right), math.min(height, bottom)
end

-- Limites de tamanho de uma peça redimensionável (caixa lógica, antes da escala): mínimo usável e máximo que cabe na
-- área com a escala pedida. O mínimo nunca passa do padrão (a peça padrão é sempre válida).
local function sizeLimits(spec, base, width, height, typography, scale, left, top, right, bottom)
    local least = spec.minSize and spec.minSize(width, height, typography) or nil
    local minW = math.min(base.width, finite(least and least.width) and least.width or base.width * .6)
    local minH = math.min(base.height, finite(least and least.height) and least.height or base.height * .6)
    local maxW = math.max(minW, (right - left) / scale)
    local maxH = math.max(minH, (bottom - top) / scale)
    return minW, minH, maxW, maxH
end

-- Cálculo comum: caixa lógica (padrão ou tamanho do jogador, limitado), escala, origem sem deslocamento (x0, y0).
local function compute(id, width, height, typography, layout, general)
    local spec = specs[id]
    if not spec or not finite(width) or not finite(height) or width <= 0 or height <= 0 then return nil end
    local base = spec.bounds(width, height, typography)
    if type(base) ~= "table" or not finite(base.left) or not finite(base.top) or not finite(base.width)
        or not finite(base.height) or base.width <= 0 or base.height <= 0 then return nil end
    local value = Pieces.Resolve(id, layout, general)
    local left, top, right, bottom = area(spec, width, height, typography)
    local roomW, roomH = right - left, bottom - top
    local unit = height / 100
    local entry = type(layout) == "table" and type(layout[id]) == "table" and layout[id] or {}
    -- Janela: cada eixo que o jogador mudou sai da área do lugar padrão e passa a valer na tela inteira.
    if spec.window then
        if finite(entry.x) or finite(entry.w) then left, right = 0, width end
        if finite(entry.y) or finite(entry.h) then top, bottom = 0, height end
        -- A escala que cabe não muda ao mover: o tamanho padrão segue medido pela área padrão.
        if finite(entry.w) or finite(entry.h) then roomW, roomH = width, height end
    end
    -- 0.55.0: tamanho do jogador. Fica entre o mínimo usável e o que cabe na área; a escala da peça nunca diminui para
    -- caber um tamanho guardado (o texto não encolhe): o tamanho é que se ajusta à tela.
    local box, limits = base, nil
    if spec.resizable then
        local l, t, r, b = left, top, right, bottom
        if spec.window then l, t, r, b = 0, 0, width, height end
        local minW, minH, maxW, maxH = sizeLimits(spec, base, width, height, typography, math.max(value.scale, 1e-6), l, t, r, b)
        limits = { minWidth = minW, minHeight = minH, maxWidth = maxW, maxHeight = maxH }
        if finite(entry.w) or finite(entry.h) then
            box = { left = base.left, top = base.top,
                width = finite(entry.w) and math.max(minW, math.min(maxW, entry.w * unit)) or base.width,
                height = finite(entry.h) and math.max(minH, math.min(maxH, entry.h * unit)) or base.height }
        end
    end
    local k = math.min(value.scale, roomW / box.width, roomH / box.height)
    if k <= 0 then return nil end
    local fx, fy = ANCHORS[spec.anchor][1], ANCHORS[spec.anchor][2]
    -- O ponto da âncora vem sempre do retângulo padrão: x e y guardados continuam valendo com outro tamanho.
    local ax, ay = base.left + base.width * fx, base.top + base.height * fy
    local w, h = box.width * k, box.height * k
    return { spec = spec, value = value, base = base, box = box, k = k, w = w, h = h, unit = unit, limits = limits,
        x0 = ax - w * fx, y0 = ay - h * fy, left = left, top = top, right = right, bottom = bottom }
end

-- Retângulo efetivo da peça na tela: o padrão escalado em torno da âncora, deslocado e mantido
-- dentro da área permitida. A escala diminui sozinha quando a peça escalada não cabe na área.
-- Devolve também `x`/`y` efetivos (depois do limite), a escala aplicada e a caixa lógica (`base`).
-- 0.55.0: peça redimensionável devolve `limits` (mínimo e máximo da caixa lógica) e `sized` quando usa o tamanho guardado.
function Pieces.Place(id, width, height, typography, layout, general)
    local c = compute(id, width, height, typography, layout, general)
    if not c then return nil end
    local x = math.max(c.left, math.min(c.right - c.w, c.x0 + c.value.x * c.unit))
    local y = math.max(c.top, math.min(c.bottom - c.h, c.y0 - c.value.y * c.unit))
    return { left = x, top = y, width = c.w, height = c.h, scale = c.k, alpha = c.value.alpha, shown = c.value.shown,
        x = (x - c.x0) / c.unit, y = (c.y0 - y) / c.unit, base = c.base, limits = c.limits, sized = c.box ~= c.base }
end

local function round(value, step)
    if not step or step <= 0 then return value end
    return math.floor(value / step + .5) * step
end
-- Valor efetivo depois do limite; igual ao pedido (a menos de arredondamento), fica o pedido
-- (o encaixe na grade não vira 0,9999...).
local function settle(asked, placed)
    if math.abs(asked - placed) < 1e-6 then return asked end
    return placed
end
local function set(result, id, x, y)
    local entry = copy(result[id]) or {}
    entry.x, entry.y = x, y
    if math.abs(x) < .001 then entry.x = nil end
    if math.abs(y) < .001 then entry.y = nil end
    result[id] = filled(entry) and entry or nil
end

-- Arrasto: posição de partida (`fromX`, `fromY`, em unidades) mais o deslocamento do cursor em unidades
-- do UIParent (`dx` para a direita, `dy` para cima). Encaixa na grade (`step`) quando pedido e respeita a área.
-- Com `pair`, a parceira recebe o mesmo deslocamento (espelhado no eixo x quando `mirror`).
-- Devolve a nova camada (cópia) e a lista de peças alteradas.
function Pieces.Drag(id, width, height, typography, layout, general, fromX, fromY, dx, dy, options)
    local spec = specs[id]
    if not spec or not spec.movable or not finite(dx) or not finite(dy) or not finite(fromX) or not finite(fromY) then return nil end
    options = options or {}
    local unit = height / 100
    local x, y = fromX + dx / unit, fromY + dy / unit
    -- options.step: passo do encaixe em unidades (o modo de edição usa .5u do mockup); padrão Pieces.GRID.
    local step = finite(options.step) and options.step > 0 and options.step or Pieces.GRID
    if options.snap then x, y = round(x, step), round(y, step) end
    local result = Pieces.Clean(layout)
    set(result, id, x, y)
    local placed = Pieces.Place(id, width, height, typography, result, general)
    if not placed then return nil end
    x, y = settle(x, placed.x), settle(y, placed.y)
    set(result, id, x, y)
    local changed = { id }
    local partner = options.pair and Pieces.Partner(id)
    if partner and specs[partner].movable then
        local px = spec.mirror and -x or x
        set(result, partner, px, y)
        local other = Pieces.Place(partner, width, height, typography, result, general)
        if other then set(result, partner, settle(px, other.x), settle(y, other.y)) end
        changed[2] = partner
    end
    return result, changed
end

-- Arrasto de uma janela pelo cabeçalho: guarda o canto superior esquerdo (unidades do UIParent) onde ela foi solta.
-- Parte do lugar calculado agora, e não do deslocamento anterior: o lugar padrão pode ter sido limitado pela área.
function Pieces.MoveTo(id, width, height, typography, layout, general, left, top)
    local result = Pieces.Clean(layout)
    local c = finite(left) and finite(top) and compute(id, width, height, typography, result, general)
    if not c or not c.spec.movable then return nil end
    set(result, id, (left - c.x0) / c.unit, (c.y0 - top) / c.unit)
    return result
end

-- Dois cliques: a peça (e a parceira, com `pair`) volta à posição padrão.
function Pieces.Restore(layout, id, options)
    local result = Pieces.Clean(layout)
    local changed = {}
    local function clear(key)
        local entry = result[key]
        if entry then entry.x, entry.y = nil, nil; if not filled(entry) then result[key] = nil end end
        changed[#changed + 1] = key
    end
    if not specs[id] then return nil end
    clear(id)
    local partner = options and options.pair and Pieces.Partner(id)
    if partner then clear(partner) end
    return result, changed
end

-- 0.55.0: redimensionar. rect = { left, top, width, height } pedido na tela (unidades do UIParent, já com a escala da
-- peça). Grava w e h (caixa lógica) e o deslocamento que põe o canto pedido no lugar; o resultado respeita o mínimo, a
-- área e a tela. Devolve a nova camada (cópia) e o retângulo efetivo (Place).
function Pieces.Resize(id, width, height, typography, layout, general, rect)
    local spec = specs[id]
    if not spec or not spec.resizable or type(rect) ~= "table" or not finite(rect.left) or not finite(rect.top)
        or not finite(rect.width) or not finite(rect.height) or rect.width <= 0 or rect.height <= 0 then return nil end
    local result = Pieces.Clean(layout)
    local first = compute(id, width, height, typography, result, general)
    if not first then return nil end
    local scale, unit = first.k, first.unit
    local entry = copy(result[id]) or {}
    entry.w, entry.h = rect.width / scale / unit, rect.height / scale / unit
    result[id] = entry
    local c = compute(id, width, height, typography, result, general)
    if not c then return nil end
    -- Tamanho efetivo (depois do limite) em unidades; o canto que não andou fica no lugar.
    entry.w, entry.h = c.box.width / unit, c.box.height / unit
    local left = math.max(c.left, math.min(c.right - c.w, rect.left))
    local top = math.max(c.top, math.min(c.bottom - c.h, rect.top))
    if spec.movable then
        set(result, id, (left - c.x0) / unit, (c.y0 - top) / unit)
        entry = result[id] or {}
        entry.w, entry.h = c.box.width / unit, c.box.height / unit
    end
    result[id] = entry
    return result, Pieces.Place(id, width, height, typography, result, general)
end

-- 0.55.0: "Restaurar tamanho": a peça volta ao tamanho padrão; posição, escala e opacidade ficam.
function Pieces.RestoreSize(layout, id)
    local result = Pieces.Clean(layout)
    if not specs[id] then return nil end
    local entry = result[id]
    if entry then entry.w, entry.h = nil, nil; if not filled(entry) then result[id] = nil end end
    return result
end
