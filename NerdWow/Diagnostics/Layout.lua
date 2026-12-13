local _, addon = ...
-- Regras de geometria compartilhadas pela verificação offline (Tests/Geometry.lua) e pelo
-- autoteste no cliente (Integration/SelfTest.lua). Lua puro: recebe retângulos já medidos em
-- unidades do UIParent (origem no canto inferior esquerdo) e devolve as falhas encontradas.
-- TOLERANCE absorve o arredondamento de pixel; RELATIVE dá 1% de folga à largura de texto
-- sem linha extra (métrica de fonte varia por arredondamento de glifo). OVERLAP ignora o
-- contato de borda entre dois textos vizinhos.
local Check = { TOLERANCE = .5, RELATIVE = .01, OVERLAP = 1, MAX_LABEL = 48 }
addon.LayoutCheck = Check

local function finite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end
local function valid(rect)
    return type(rect) == "table" and finite(rect.left) and finite(rect.bottom) and finite(rect.width)
        and finite(rect.height) and rect.width >= 0 and rect.height >= 0
end
Check.Valid = valid

function Check.Intersect(a, b)
    if not valid(a) or not valid(b) then return nil end
    local left, bottom = math.max(a.left, b.left), math.max(a.bottom, b.bottom)
    local right, top = math.min(a.left + a.width, b.left + b.width), math.min(a.bottom + a.height, b.bottom + b.height)
    if right <= left or top <= bottom then return nil end
    return { left = left, bottom = bottom, width = right - left, height = top - bottom }
end

function Check.Margin(width)
    return math.max(Check.TOLERANCE, Check.RELATIVE * (finite(width) and width or 0))
end

-- Lados em que o retângulo passa do limite, com o excesso em unidades de UI.
local function outside(inner, outer)
    local tolerance, parts = Check.TOLERANCE, {}
    local function side(excess, name)
        if excess > tolerance then parts[#parts + 1] = string.format("%s +%.1f", name, excess) end
    end
    side(outer.left - inner.left, "esquerda")
    side(inner.left + inner.width - outer.left - outer.width, "direita")
    side(outer.bottom - inner.bottom, "base")
    side(inner.bottom + inner.height - outer.bottom - outer.height, "topo")
    if #parts > 0 then return table.concat(parts, ", ") end
end

-- Nome legível de uma região: sem códigos de cor/ícone, cortado em limite UTF-8.
function Check.Label(kind, text)
    local value = type(text) == "string" and text or ""
    value = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "[ícone]"):gsub("[\r\n\t]+", " ")
    value = value:match("^%s*(.-)%s*$")
    if #value > Check.MAX_LABEL then
        local stop = Check.MAX_LABEL
        while stop > 0 and value:byte(stop + 1) and value:byte(stop + 1) >= 128 and value:byte(stop + 1) < 192 do stop = stop - 1 end
        value = value:sub(1, stop) .. "…"
    end
    if value == "" then return kind or "região" end
    return string.format('%s "%s"', kind or "texto", value)
end

-- Parte da caixa que o texto realmente ocupa: largura natural (limitada à caixa) e altura do
-- texto, posicionadas pelo alinhamento. Sem alinhamento, vale o padrão do cliente (centro/meio).
-- A sobreposição compara essa área, não a caixa: duas caixas vizinhas podem se cruzar sem que
-- um glifo encoste no outro (número da escolha e quantidade sobre o mesmo ícone, por exemplo).
function Check.Ink(rect, natural, height, justifyH, justifyV)
    if not valid(rect) then return nil end
    local width = finite(natural) and natural >= 0 and math.min(rect.width, natural) or rect.width
    local tall = finite(height) and height >= 0 and math.min(rect.height, height) or rect.height
    local left, bottom = rect.left + (rect.width - width) / 2, rect.bottom + (rect.height - tall) / 2
    if justifyH == "LEFT" then left = rect.left elseif justifyH == "RIGHT" then left = rect.left + rect.width - width end
    if justifyV == "BOTTOM" then bottom = rect.bottom elseif justifyV == "TOP" then bottom = rect.bottom + rect.height - tall end
    return { left = left, bottom = bottom, width = width, height = tall }
end

-- Partes da janela da moldura (Window.Parts(): head, body, foot) com o nome usado em record.part e area.window.
Check.WINDOW_PARTS = { head = "cabeçalho", body = "corpo", foot = "rodapé" }
function Check.WindowParts(parts)
    local result = {}
    if type(parts) ~= "table" then return result end
    for key, name in pairs(Check.WINDOW_PARTS) do
        if parts[key] ~= nil then result[parts[key]] = name end
    end
    return result
end

-- records: lista de { name, kind = "text" | "control" | "decor", rect, ink?, clip?, natural?, wrap?, truncated?, paper?,
-- part?, scrolled? }. area: { screen = rect, paper = rect?, window = { [parte] = rect }? }. Devolve a lista de falhas
-- { check, region, detail }.
-- 0.23.1: janela da moldura da Identidade (Configurações, Sobre). area.window traz o conteúdo útil de cada parte
-- (cabeçalho, corpo e rodapé, já dentro da borda e do aro); record.part diz em qual parte o texto está. O texto inteiro,
-- sem o recorte, precisa caber na parte: texto cortado pela borda do corpo ou que passa do rodapé reprova
-- (window_overflow). Numa rolagem (record.scrolled) o recorte vertical é o próprio rolar: só a largura conta.
function Check.Evaluate(records, area)
    if type(records) ~= "table" or type(area) ~= "table" or not valid(area.screen) then return nil, "invalid_layout_input" end
    local failures, texts = {}, {}
    local function fail(check, record, detail)
        failures[#failures + 1] = { check = check, region = record.name or record.kind or "região", detail = detail }
    end
    for _, record in ipairs(records) do
        if type(record) == "table" and valid(record.rect) and record.kind == "text" and record.part ~= nil
            and type(area.window) == "table" and valid(area.window[record.part]) then
            local ink, box = valid(record.ink) and record.ink or record.rect, area.window[record.part]
            if record.scrolled then box = { left = box.left, bottom = ink.bottom, width = box.width, height = ink.height } end
            local out = outside(ink, box)
            if out then fail("window_overflow", record, string.format("fora do %s: %s", record.part, out)) end
        end
        if type(record) == "table" and valid(record.rect) then
            local seen = record.rect
            if record.clip ~= nil then seen = Check.Intersect(record.rect, record.clip) end
            -- Totalmente recortado por uma rolagem: não aparece, nada a verificar.
            if seen then
                if record.kind == "text" then
                    if record.wrap == false and finite(record.natural)
                        and record.natural > record.rect.width + Check.Margin(record.rect.width) then
                        fail("text_overflow", record, string.format("texto %.1f > caixa %.1f", record.natural, record.rect.width))
                    elseif record.truncated == true then
                        fail("text_truncated", record, string.format("truncado na caixa %.1f×%.1f", record.rect.width, record.rect.height))
                    end
                    local ink = valid(record.ink) and record.ink or record.rect
                    if record.clip ~= nil then ink = Check.Intersect(ink, record.clip) end
                    if ink then texts[#texts + 1] = { record = record, seen = ink } end
                end
                local out = outside(seen, area.screen)
                if out then fail("off_screen", record, out) end
                -- Varetas, sombras e molduras decoram a borda do papel: só conteúdo precisa ficar dentro.
                if record.paper and record.kind ~= "decor" and valid(area.paper) then
                    out = outside(seen, area.paper)
                    if out then fail("off_paper", record, out) end
                end
                -- Fala, nome do NPC, dicas e botões da cena não podem tocar o pergaminho de fora.
                if not record.paper and record.kind ~= "decor" and valid(area.paper) then
                    local drawn = record.kind == "text" and valid(record.ink) and record.ink or seen
                    if record.clip ~= nil then drawn = Check.Intersect(drawn, record.clip) end
                    local hit = drawn and Check.Intersect(drawn, area.paper)
                    if hit and hit.width > Check.OVERLAP and hit.height > Check.OVERLAP then
                        fail("over_paper", record, string.format("sobre o pergaminho (%.1f×%.1f)", hit.width, hit.height))
                    end
                end
            end
        end
    end
    -- Texto sobre texto, comparando a área desenhada (ink) de cada um.
    for i = 1, #texts do
        for j = i + 1, #texts do
            local hit = Check.Intersect(texts[i].seen, texts[j].seen)
            if hit and hit.width > Check.OVERLAP and hit.height > Check.OVERLAP then
                fail("overlap", texts[i].record, string.format("sobre %s (%.1f×%.1f)",
                    texts[j].record.name or "texto", hit.width, hit.height))
            end
        end
    end
    return failures
end
