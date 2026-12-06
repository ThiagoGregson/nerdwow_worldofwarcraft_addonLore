local _, addon = ...
-- Registro de peças da interface (Peças-e-Perfis.md). Módulo puro: não conhece frames nem o cliente.
-- Cada peça se registra uma vez com identificador, capítulo, âncora, posição padrão e o que pode
-- mudar. A posição é guardada como deslocamento em unidades de 1% da altura do UIParent, a partir
-- do lugar padrão: o mesmo valor vale em 16:9, 21:9 e 32:9. O eixo y cresce para cima, como no jogo.
-- Retângulos aqui usam origem no canto superior esquerdo do UIParent (left, top, width, height).
local Pieces = { GRID = 1, LIMIT = 100 }
addon.Pieces = Pieces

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
--   movable, scalable, fades, hideable, pair, mirror, x, y, scale, alpha, shown }
function Pieces.Register(spec)
    if type(spec) ~= "table" or not identifier(spec.id) or type(spec.title) ~= "string" or spec.title == ""
        or not identifier(spec.chapter) or not ANCHORS[spec.anchor] or type(spec.bounds) ~= "function"
        or spec.area ~= nil and type(spec.area) ~= "function" then return nil, "invalid_piece" end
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
    specs[spec.id] = value; order[#order + 1] = spec.id
    return true
end
function Pieces.Get(id) return copy(specs[id]) end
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

-- Camada de posições de um perfil: { [id] = { x, y, scale, alpha, shown } }, só o que difere do padrão.
-- Valores fora do formato são descartados campo a campo; peças ainda não registradas são preservadas
-- (um perfil salvo numa versão mais nova não perde as peças que esta não conhece).
function Pieces.Clean(layout)
    local result = {}
    if type(layout) ~= "table" then return result end
    for id, entry in pairs(layout) do
        if identifier(id) and type(entry) == "table" then
            local clean = {}
            for _, key in ipairs({ "x", "y" }) do
                if finite(entry[key]) and math.abs(entry[key]) <= Pieces.LIMIT then clean[key] = entry[key] end
            end
            if finite(entry.scale) and entry.scale >= .5 and entry.scale <= 2 then clean.scale = entry.scale end
            if finite(entry.alpha) and entry.alpha >= 0 and entry.alpha <= 1 then clean.alpha = entry.alpha end
            if type(entry.shown) == "boolean" then clean.shown = entry.shown end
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

-- Retângulo efetivo da peça na tela: o padrão escalado em torno da âncora, deslocado e mantido
-- dentro da área permitida. A escala diminui sozinha quando a peça escalada não cabe na área.
-- Devolve também `x`/`y` efetivos (depois do limite), a escala aplicada e a caixa lógica (`base`).
function Pieces.Place(id, width, height, typography, layout, general)
    local spec = specs[id]
    if not spec or not finite(width) or not finite(height) or width <= 0 or height <= 0 then return nil end
    local base = spec.bounds(width, height, typography)
    if type(base) ~= "table" or not finite(base.left) or not finite(base.top) or not finite(base.width)
        or not finite(base.height) or base.width <= 0 or base.height <= 0 then return nil end
    local value = Pieces.Resolve(id, layout, general)
    local left, top, right, bottom = area(spec, width, height, typography)
    local k = math.min(value.scale, (right - left) / base.width, (bottom - top) / base.height)
    if k <= 0 then return nil end
    local fx, fy = ANCHORS[spec.anchor][1], ANCHORS[spec.anchor][2]
    local ax, ay = base.left + base.width * fx, base.top + base.height * fy
    local w, h = base.width * k, base.height * k
    local unit = height / 100
    local x0, y0 = ax - w * fx, ay - h * fy
    local x = math.max(left, math.min(right - w, x0 + value.x * unit))
    local y = math.max(top, math.min(bottom - h, y0 - value.y * unit))
    return { left = x, top = y, width = w, height = h, scale = k, alpha = value.alpha, shown = value.shown,
        x = (x - x0) / unit, y = (y0 - y) / unit, base = base }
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
