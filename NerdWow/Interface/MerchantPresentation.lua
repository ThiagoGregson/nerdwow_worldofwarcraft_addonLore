local _, addon = ...
-- Projeção do vendedor para a janela: categorias, busca sem acento, filtros, quantidade e avisos.
-- Lua puro: nenhuma leitura da API.
local Presentation = { CATEGORIES = { "all", "trade", "consumable", "equipment", "misc" } }
addon.MerchantPresentation = Presentation
local CLASS = { [0] = "consumable", [1] = "equipment", [2] = "equipment", [4] = "equipment",
    [3] = "trade", [5] = "trade", [7] = "trade", [8] = "trade", [9] = "trade", [19] = "trade" }
-- Acentos comuns do português e de nomes do jogo, em UTF-8.
local FOLD = { ["á"]="a",["à"]="a",["â"]="a",["ã"]="a",["ä"]="a",["é"]="e",["è"]="e",["ê"]="e",["ë"]="e",
    ["í"]="i",["ì"]="i",["î"]="i",["ï"]="i",["ó"]="o",["ò"]="o",["ô"]="o",["õ"]="o",["ö"]="o",
    ["ú"]="u",["ù"]="u",["û"]="u",["ü"]="u",["ç"]="c",["ñ"]="n",
    ["Á"]="a",["À"]="a",["Â"]="a",["Ã"]="a",["Ä"]="a",["É"]="e",["È"]="e",["Ê"]="e",["Ë"]="e",
    ["Í"]="i",["Ì"]="i",["Î"]="i",["Ï"]="i",["Ó"]="o",["Ò"]="o",["Ô"]="o",["Õ"]="o",["Ö"]="o",
    ["Ú"]="u",["Ù"]="u",["Û"]="u",["Ü"]="u",["Ç"]="c",["Ñ"]="n" }

function Presentation.Category(item)
    return item and CLASS[item.classID] or "misc"
end

function Presentation.Fold(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("[\195][\128-\191]", function(char) return FOLD[char] or char end)
    return text:lower()
end

function Presentation.Build(model)
    if type(model) ~= "table" or model.kind ~= "merchant" then return nil, "invalid_merchant" end
    return { kind = "merchant", moment = "MERCHANT", npc = model.npc, location = model.location,
        text = addon.Text.merchantGreeting, merchant = model, entries = {} }
end

function Presentation.NewState() return { tab = "buy", category = "all", search = "", usable = false } end

-- Linhas visíveis do estado atual; a ordem do vendedor é preservada.
function Presentation.Rows(model, state)
    local rows = {}
    if not model then return rows end
    local query = Presentation.Fold(state.search or ""):match("^%s*(.-)%s*$")
    local buyback = state.tab == "buyback"
    for _, item in ipairs(buyback and model.buyback or model.items) do
        local visible = query == "" or Presentation.Fold(item.name):find(query, 1, true) ~= nil
        if visible and not buyback then
            if state.category ~= "all" and Presentation.Category(item) ~= state.category then visible = false end
            if state.usable and not item.usable then visible = false end
        end
        if visible then rows[#rows + 1] = Presentation.Row(item, model, buyback) end
    end
    return rows
end

function Presentation.Counts(model, state)
    local counts = { buy = #model.items, buyback = #model.buyback }
    for _, key in ipairs(Presentation.CATEGORIES) do counts[key] = 0 end
    for _, item in ipairs(model.items) do
        if not state.usable or item.usable then
            counts.all = counts.all + 1
            local category = Presentation.Category(item)
            counts[category] = counts[category] + 1
        end
    end
    return counts
end

function Presentation.Row(item, model, buyback)
    local Merchant = addon.Merchant
    local row = { item = item, index = item.index, buyback = buyback == true, name = item.name, icon = item.icon,
        quality = item.quality, unusable = not item.usable, notes = {} }
    if buyback then
        row.cost = { money = item.price, currencies = {}, items = {} }
        row.count = item.quantity
        row.affordable = model.money == nil or model.money >= item.price
        return row
    end
    row.cost = Merchant.Cost(item, item.stack)
    row.count = item.stack
    row.affordable = Merchant.Affordable(item, model.money)
    row.soldOut = item.available == 0
    row.limit = Merchant.Limit(item, model.money)
    row.multiple = math.max(item.maxStack, item.stack) > item.stack and row.limit > item.stack
    if row.soldOut then row.notes[#row.notes + 1] = addon.Text.merchantSoldOut
    elseif item.available > 0 then row.notes[#row.notes + 1] = string.format(addon.Text.merchantStock, item.available) end
    if item.stack > 1 then row.notes[#row.notes + 1] = string.format(addon.Text.merchantStack, item.stack) end
    if row.unusable then table.insert(row.notes, 1, addon.Text.merchantUnusable) end
    return row
end

-- Painel de quantidade: valor ajustado ao lote e ao limite, com o total correspondente.
function Presentation.Quantity(item, money, value)
    local Merchant = addon.Merchant
    local limit = Merchant.Limit(item, money)
    local quantity = Merchant.Clamp(item, value, money)
    return { quantity = quantity, limit = limit, step = item.stack, cost = Merchant.Cost(item, math.max(quantity, item.stack)),
        valid = quantity >= item.stack }
end

function Presentation.Coins(copper)
    copper = math.max(0, math.floor(tonumber(copper) or 0))
    return math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
end

function Presentation.Durability(value)
    if type(value) ~= "number" then return nil end
    return math.floor(value * 100 + .5)
end

function Presentation.Recorded(kind, payload)
    local template = addon.Text.merchantRecorded[kind]
    if not template then return nil end
    if kind == addon.Merchant.REPAIR then return template end
    -- Compra, recompra e venda: o nome e a quantidade.
    local name = payload and payload.item and payload.item.name or ""
    if payload and payload.quantity and payload.quantity > 1 then name = name .. " ×" .. payload.quantity end
    return string.format(template, name)
end

function Presentation.Hint(quantityOpen, combat, junkOpen)
    if combat then return addon.Text.cinemaHintCombat end
    if junkOpen then return addon.Text.merchantHintJunk end
    return quantityOpen and addon.Text.merchantHintQuantity or addon.Text.merchantHint
end

-- Pergaminho de comércio: loja e bolsa em duas colunas de mesma largura, encostado à direita.
-- Medidas do mockup aprovado (bolsa.html) em múltiplos do corpo do texto; a fala fica à esquerda.
Presentation.DOCK = { column = 30, divider = 1.6, maximum = .64, right = .035, top = .115, bottom = .045 }
-- Largura das faixas de cinema com a bolsa do NerdWow desligada (fração da tela).
Presentation.BAR_NATIVE = .48
-- Largura mínima da coluna da loja (em corpos de texto) quando as bolsas da Blizzard apertam o pergaminho.
Presentation.NATIVE_MINIMUM = 24
-- bagsLeft: borda esquerda das bolsas da Blizzard abertas (unidades do UIParent), só com a bolsa desligada.
-- Pergaminho do comércio com as duas colunas, no lugar padrão (origem no canto superior esquerdo).
function Presentation.Dock(width, height, typography)
    local layout = addon.Conversation.Layout(width, height, nil, typography)
    if not layout then return nil end
    local D, t = Presentation.DOCK, layout.typography
    local em = t.body
    local divider = math.ceil(D.divider * em)
    local column = math.floor(D.column * em)
    if 2 * column + divider > width * D.maximum then column = math.floor((width * D.maximum - divider) / 2) end
    local dockWidth = 2 * column + divider
    return { left = width - height * D.right - dockWidth, top = height * D.top, width = dockWidth,
        height = height * (1 - D.top - D.bottom), column = column, divider = divider, em = em }
end
-- Área em que o comércio pode andar: à esquerda fica a fala do vendedor (o mesmo mínimo do recuo
-- diante das bolsas da Blizzard); acima, a faixa de cinema.
function Presentation.DockArea(width, height, typography)
    local layout = addon.Conversation.Layout(width, height, nil, typography)
    if not layout then return nil end
    local s, t = layout.scale, layout.typography
    return { left = math.max(32 * s, width * .045) + 84 * t.unit + 192 * s, top = height * .1,
        right = width - 8 * s, bottom = height * .97 }
end
addon.Pieces.Register({ id = "merchant", title = "Comércio", chapter = "dialogue", anchor = "TOPRIGHT", pair = "quest",
    bounds = Presentation.Dock, area = Presentation.DockArea })

-- pieces (opcional): {layout, general} da conversa. dock.left/dock.top são o lugar efetivo na tela;
-- larguras e alturas ficam na medida do próprio pergaminho, que a vista escala por dock.scale.
function Presentation.Layout(width, height, lineWidth, typography, nativeBags, bagsLeft, pieces)
    local layout = addon.Conversation.Layout(width, height, lineWidth, typography)
    if not layout then return nil end
    local s, t = layout.scale, layout.typography
    local em = t.body
    layout.dock = Presentation.Dock(width, height, t)
    layout.dock.scale, layout.dock.alpha = 1, 1
    if pieces then
        local placed = addon.Pieces.Place("merchant", width, height, t, pieces.layout, pieces.general)
        if placed then
            layout.dock.left, layout.dock.top, layout.dock.scale, layout.dock.alpha = placed.left, placed.top, placed.scale, placed.alpha
        end
    end
    local k = layout.dock.scale
    local column, divider = layout.dock.column, layout.dock.divider
    layout.paperLeft, layout.paperTop = layout.dock.left, layout.dock.top
    layout.paperWidth, layout.paperHeight = column, layout.dock.height
    -- Bolsa do NerdWow desligada: o pergaminho fica só com a coluna da loja, no mesmo lugar; a coluna
    -- da bolsa fica livre para as bolsas que o jogo ancora à direita. As faixas de cinema cobrem só
    -- a parte esquerda da tela (BAR_NATIVE), deixando a direita para essas bolsas.
    layout.barWidth = width
    local crest = 84 * t.unit
    local left = math.max(32 * s, width * .045) + crest
    if nativeBags then
        layout.dock.width, layout.dock.divider = column, 0
        layout.barWidth = width * Presentation.BAR_NATIVE
        -- Bolsas da Blizzard abertas: o pergaminho termina um divisor antes delas. Primeiro ele anda para
        -- a esquerda, até onde a fala ainda cabe; se não bastar, a coluna estreita até o mínimo.
        local overflow = type(bagsLeft) == "number" and layout.dock.left + column * k - (bagsLeft - divider * k) or 0
        if overflow > 0 then
            local earliest = left + 192 * s
            local shift = math.min(overflow, math.max(0, layout.dock.left - earliest))
            local narrowed = math.max(math.floor(Presentation.NATIVE_MINIMUM * em), column - (overflow - shift) / k)
            layout.dock.left = layout.dock.left - shift
            column = math.min(column, narrowed)
            layout.dock.width, layout.dock.column = column, column
            layout.paperLeft, layout.paperWidth = layout.dock.left, column
        end
    end
    -- Fala do vendedor só na área livre à esquerda do pergaminho e dentro da faixa; atalhos no canto
    -- superior esquerdo.
    local available = math.min(layout.dock.left, layout.barWidth) - 32 * s - left
    layout.textWidth = math.min(layout.textWidth, available)
    -- No limite do recuo (192s - 32s), o arredondamento da subtração
    -- pode perder uma fração de pixel e rejeitar uma coluna que cabe.
    if layout.textWidth + .000001 < 160 * s then return nil end
    layout.textWidth = math.max(layout.textWidth,160 * s)
    layout.textLeft = left
    layout.contentWidth = layout.textWidth + crest
    layout.hintLeft = true
    return layout
end
