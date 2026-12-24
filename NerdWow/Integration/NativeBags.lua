local _, addon = ...
-- Bolsas visíveis para o comércio, o cinema e o autoteste: as da Blizzard (ContainerFrames, com a substituição
-- desligada) e a aba Bolsas do NerdWow (com ela ligada). Só leitura de visibilidade e retângulo, em unidades do
-- UIParent. Nada aqui altera, mostra ou esconde frame (quem esconde as bolsas padrão é Integration/BagWindow.lua).
-- Fonte (12.1.5, Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua e .xml): as bolsas ficam na camada
-- MEDIUM, ancoradas no canto inferior direito; abrir ou fechar uma bolsa reposiciona as demais e dispara
-- "ContainerFrame.OpenBag"/"ContainerFrame.CloseBag" no EventRegistry, sem evento próprio de reposicionamento.
local NativeBags = { NAMES = { "ContainerFrameCombinedBags" } }
addon.NativeBags = NativeBags
for index = 1, 13 do NativeBags.NAMES[#NativeBags.NAMES + 1] = "ContainerFrame" .. index end
local lookup = {}
for _, name in ipairs(NativeBags.NAMES) do lookup[name] = true end
local watchers, watching, queued = {}, false, false
local EPSILON = .01

local function global(name) return rawget(_G, name) end
local function number(value)
    if type(issecretvalue) == "function" and issecretvalue(value) then return nil end
    if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then return nil end
    return value
end
local function call(frame, method)
    if type(frame) ~= "table" then return nil end
    local fn = frame[method]
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, frame)
    if not ok then return nil end
    return a, b, c, d
end

function NativeBags.IsBag(name) return lookup[name] == true end

-- 0.53.0: a aba Bolsas que substitui a bolsa do jogo (Integration/BagsWindow.lua) conta como bolsa visível: o comércio
-- abre ao lado dela, o cinema mantém o alfa dela e o escudo deixa o vão. NAMES ganha a raiz (alfa do cinema); o retângulo
-- é o do quadro da janela, não o da raiz (que cobre a tela).
local REPLACEMENT = "NerdWowAccountItems"
NativeBags.NAMES[#NativeBags.NAMES + 1] = REPLACEMENT
lookup[REPLACEMENT] = true
NativeBags.REPLACEMENT = REPLACEMENT
local function rectFrame(name)
    if name == REPLACEMENT then
        local ui = addon.BagsWindowUI
        local surface = ui and ui.IsShown and ui.IsShown() and ui.Surface() or nil
        return surface and surface.frame or nil
    end
    return global(name)
end

-- Retângulos das bolsas visíveis. Valor secreto, erro ou frame ausente: a bolsa fica de fora.
function NativeBags.Rects()
    local result = {}
    local base = number(call(global("UIParent"), "GetEffectiveScale")) or 1
    for _, name in ipairs(NativeBags.NAMES) do
        local frame = rectFrame(name)
        if type(frame) == "table" and call(frame, "IsVisible") == true then
            local left, bottom, width, height = call(frame, "GetRect")
            left, bottom, width, height = number(left), number(bottom), number(width), number(height)
            local k = (number(call(frame, "GetEffectiveScale")) or base) / base
            if left and bottom and width and height and width > 0 and height > 0 then
                result[#result + 1] = { name = name, left = left * k, bottom = bottom * k, width = width * k, height = height * k }
            end
        end
    end
    return result
end

-- Controles das bolsas que saem da borda do frame (o PortraitButton, ícone da bolsa no canto superior
-- esquerdo, fica parte fora do GetRect): filhos diretos visíveis, com clique, que ultrapassam a bolsa.
-- Devolve { frame, name, left, bottom, width, height } em unidades do UIParent.
function NativeBags.Controls()
    local result = {}
    local base = number(call(global("UIParent"), "GetEffectiveScale")) or 1
    for _, bag in ipairs(NativeBags.Rects()) do
        local frame = rectFrame(bag.name)
        -- A janela substituta não tem controles fora da borda (o vão é o quadro).
        if bag.name == REPLACEMENT then frame = nil end
        local children = { call(frame, "GetChildren") }
        for _, child in ipairs(children) do
            local clicks = call(child, "IsMouseClickEnabled")
            if clicks == nil then clicks = call(child, "IsMouseEnabled") end
            if type(child) == "table" and call(child, "IsVisible") == true and clicks == true then
                local left, bottom, width, height = call(child, "GetRect")
                left, bottom, width, height = number(left), number(bottom), number(width), number(height)
                local k = (number(call(child, "GetEffectiveScale")) or base) / base
                if left and bottom and width and height and width > 0 and height > 0 then
                    left, bottom, width, height = left * k, bottom * k, width * k, height * k
                    if left < bag.left - EPSILON or bottom < bag.bottom - EPSILON or left + width > bag.left + bag.width + EPSILON
                        or bottom + height > bag.bottom + bag.height + EPSILON then
                        result[#result + 1] = { frame = child, name = bag.name, left = left, bottom = bottom, width = width, height = height }
                    end
                end
            end
        end
    end
    return result
end
-- Área de clique das bolsas: os retângulos delas e os controles que saem da borda. É o vão do escudo.
function NativeBags.ClickRects()
    local result = NativeBags.Rects()
    for _, control in ipairs(NativeBags.Controls()) do
        result[#result + 1] = { name = control.name, left = control.left, bottom = control.bottom, width = control.width, height = control.height }
    end
    return result
end

-- União das bolsas visíveis, ou nil quando nenhuma está aberta.
function NativeBags.Bounds()
    local left, bottom, right, top
    for _, rect in ipairs(NativeBags.Rects()) do
        left = math.min(left or rect.left, rect.left); bottom = math.min(bottom or rect.bottom, rect.bottom)
        right = math.max(right or rect.left + rect.width, rect.left + rect.width)
        top = math.max(top or rect.bottom + rect.height, rect.bottom + rect.height)
    end
    if not left then return nil end
    return { left = left, bottom = bottom, width = right - left, height = top - bottom }
end

-- Complemento exato da união dos retângulos dentro da tela (0,0)-(width,height), em peças retangulares.
-- A tela é cortada em faixas verticais nas bordas esquerda e direita das bolsas. Em cada faixa, os
-- intervalos verticais sem bolsa viram peças. Faixas vizinhas com os mesmos intervalos se fundem.
-- Bolsas separadas, desalinhadas ou sobrepostas dão o mesmo resultado: só a área delas fica livre.
function NativeBags.Cover(width, height, rects)
    width, height = number(width), number(height)
    if not width or not height or width <= 0 or height <= 0 then return nil end
    local boxes, xs = {}, { 0, width }
    for _, rect in ipairs(rects or {}) do
        local left, bottom = math.max(0, rect.left), math.max(0, rect.bottom)
        local right, top = math.min(width, rect.left + rect.width), math.min(height, rect.bottom + rect.height)
        if right - left > EPSILON and top - bottom > EPSILON then
            boxes[#boxes + 1] = { left = left, right = right, bottom = bottom, top = top }
            xs[#xs + 1], xs[#xs + 2] = left, right
        end
    end
    table.sort(xs)
    local pieces, previous, previousKey = {}, {}, nil
    for index = 2, #xs do
        local x1, x2 = xs[index - 1], xs[index]
        if x2 - x1 > EPSILON then
            local spans = {}
            for _, box in ipairs(boxes) do
                if box.left <= x1 + EPSILON and box.right >= x2 - EPSILON then spans[#spans + 1] = { box.bottom, box.top } end
            end
            table.sort(spans, function(a, b) return a[1] < b[1] end)
            local gaps, y = {}, 0
            for _, span in ipairs(spans) do
                if span[1] - y > EPSILON then gaps[#gaps + 1] = { y, span[1] } end
                y = math.max(y, span[2])
            end
            if height - y > EPSILON then gaps[#gaps + 1] = { y, height } end
            local parts = {}
            for _, gap in ipairs(gaps) do parts[#parts + 1] = string.format("%.3f:%.3f", gap[1], gap[2]) end
            local key = table.concat(parts, "|")
            if key == previousKey then
                for _, piece in ipairs(previous) do piece.width = x2 - piece.left end
            else
                previous, previousKey = {}, key
                for _, gap in ipairs(gaps) do
                    local piece = { left = x1, bottom = gap[1], width = x2 - x1, height = gap[2] - gap[1] }
                    pieces[#pieces + 1] = piece; previous[#previous + 1] = piece
                end
            end
        end
    end
    return pieces
end

-- Avisa quando as bolsas abrem ou fecham, no quadro seguinte, depois do reposicionamento da Blizzard.
local notifyPending = false
function NativeBags.Notify()
    if notifyPending or #watchers == 0 then return end
    notifyPending = true
    local timer = global("C_Timer")
    local function run() notifyPending = false; for _, watcher in ipairs(watchers) do watcher() end end
    if type(timer) == "table" and type(timer.After) == "function" then addon.Performance.Timer("NativeBags.After",timer.After,0, run) else run() end
end
function NativeBags.Watch(callback)
    watchers[#watchers + 1] = callback
    if watching then return end
    local registry, timer = global("EventRegistry"), global("C_Timer")
    if type(registry) ~= "table" or type(registry.RegisterCallback) ~= "function" then return end
    watching = true
    local owner = {}
    local function changed()
        if queued then return end
        queued = true
        local function notify()
            queued = false
            for _, watcher in ipairs(watchers) do watcher() end
        end
        if type(timer) == "table" and type(timer.After) == "function" then addon.Performance.Timer("NativeBags.After2",timer.After,0, notify) else notify() end
    end
    for _, event in ipairs({ "ContainerFrame.OpenBag", "ContainerFrame.CloseBag" }) do
        registry:RegisterCallback(event, addon.Performance.Wrap("NativeBags."..event,changed), owner)
    end
end
