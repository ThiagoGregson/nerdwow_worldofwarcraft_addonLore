local _, addon = ...
-- Bolsas da Blizzard (ContainerFrames) para o comércio com a bolsa do NerdWow desligada: só leitura de
-- visibilidade e retângulo, em unidades do UIParent. Nada aqui altera, mostra ou esconde frame da Blizzard.
-- Fonte (12.1.5, Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua e .xml): as bolsas ficam na camada
-- MEDIUM, ancoradas no canto inferior direito; abrir ou fechar uma bolsa reposiciona as demais e dispara
-- "ContainerFrame.OpenBag"/"ContainerFrame.CloseBag" no EventRegistry, sem evento próprio de reposicionamento.
local NativeBags = { NAMES = { "ContainerFrameCombinedBags" } }
addon.NativeBags = NativeBags
for index = 1, 13 do NativeBags.NAMES[#NativeBags.NAMES + 1] = "ContainerFrame" .. index end
local lookup = {}
for _, name in ipairs(NativeBags.NAMES) do lookup[name] = true end
local watchers, watching, queued = {}, false, false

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

-- Retângulos das bolsas visíveis. Valor secreto, erro ou frame ausente: a bolsa fica de fora.
function NativeBags.Rects()
    local result = {}
    local base = number(call(global("UIParent"), "GetEffectiveScale")) or 1
    for _, name in ipairs(NativeBags.NAMES) do
        local frame = global(name)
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

-- Avisa quando as bolsas abrem ou fecham, no quadro seguinte, depois do reposicionamento da Blizzard.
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
        if type(timer) == "table" and type(timer.After) == "function" then timer.After(0, notify) else notify() end
    end
    for _, event in ipairs({ "ContainerFrame.OpenBag", "ContainerFrame.CloseBag" }) do
        registry:RegisterCallback(event, changed, owner)
    end
end
