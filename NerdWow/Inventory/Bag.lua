local _, addon = ...
-- Domínio da bolsa: leitura normalizada, grade em linhas, busca, lixo e plano de venda de lixo.
-- Lua puro: nenhuma leitura da API. Serve ao modo vendedor e, depois, à bolsa sozinha.
local Bag = { BACKPACK = 0, REAGENT = 5, MAX_BAGS = 6, MAX_SLOTS = 98, COLUMNS = 10,
    EQUIPMENT = { [2] = true, [4] = true } }
addon.Bag = Bag
local MAX = 9007199254740991
local function integer(value, minimum, maximum)
    return type(value) == "number" and value >= minimum and value <= (maximum or MAX) and value == math.floor(value)
end
local function text(value) return type(value) == "string" and value ~= "" end

-- raw = { owner?, money?, junkCount?, junkEnabled?, currencies = {{name, icon, quantity}},
--         bags = {{ id, name?, icon?, size, free?, reagent?, excludeJunk?, slots = { [slot] = item } }} }
-- item = { itemID, name?, icon?, count, quality?, link?, level?, classID?, isNew?, noValue?, locked?, sellPrice? }
function Bag.Snapshot(raw)
    if type(raw) ~= "table" then return nil, "invalid_bag" end
    local model = { kind = "bag", owner = text(raw.owner) and raw.owner or nil,
        money = integer(raw.money, 0) and raw.money or nil, bags = {}, items = {}, currencies = {},
        main = { free = 0, total = 0 }, reagent = { free = 0, total = 0, present = false },
        junkCount = integer(raw.junkCount, 0) and raw.junkCount or nil, junkEnabled = raw.junkEnabled ~= false }
    local seen = {}
    for _, bag in ipairs(type(raw.bags) == "table" and raw.bags or {}) do
        if #model.bags >= Bag.MAX_BAGS then break end
        if type(bag) == "table" and integer(bag.id, 0, Bag.REAGENT) and not seen[bag.id] and integer(bag.size, 1, Bag.MAX_SLOTS) then
            seen[bag.id] = true
            local reagent = bag.id == Bag.REAGENT or bag.reagent == true
            local entry = { id = bag.id, name = text(bag.name) and bag.name or nil, icon = bag.icon, size = bag.size,
                reagent = reagent, excludeJunk = bag.excludeJunk == true, free = 0 }
            for slot = 1, bag.size do
                local item = type(bag.slots) == "table" and bag.slots[slot]
                if type(item) == "table" and integer(item.itemID, 1) then
                    local value = { bag = bag.id, slot = slot, itemID = item.itemID, name = text(item.name) and item.name or nil,
                        icon = item.icon, link = text(item.link) and item.link or nil,
                        count = integer(item.count, 1) and item.count or 1,
                        quality = integer(item.quality, 0, 8) and item.quality or nil,
                        level = integer(item.level, 1) and item.level or nil,
                        classID = integer(item.classID, 0) and item.classID or nil,
                        isNew = item.isNew == true, noValue = item.noValue == true, locked = item.locked == true,
                        sellPrice = integer(item.sellPrice, 0) and item.sellPrice or nil, reagent = reagent }
                    value.equipment = value.classID ~= nil and Bag.EQUIPMENT[value.classID] == true
                    value.junk = value.quality == 0 and not value.noValue and (value.sellPrice or 0) > 0 and not entry.excludeJunk
                    model.items[#model.items + 1] = value
                else
                    entry.free = entry.free + 1
                end
            end
            local group = reagent and model.reagent or model.main
            group.free, group.total = group.free + entry.free, group.total + bag.size
            if reagent then model.reagent.present = true end
            model.bags[#model.bags + 1] = entry
        end
    end
    table.sort(model.bags, function(a, b) return a.id < b.id end)
    table.sort(model.items, function(a, b) return a.bag < b.bag or a.bag == b.bag and a.slot < b.slot end)
    for index, currency in ipairs(type(raw.currencies) == "table" and raw.currencies or {}) do
        if index > 3 then break end
        if type(currency) == "table" and integer(currency.quantity, 0) then
            model.currencies[#model.currencies + 1] = { name = text(currency.name) and currency.name or nil,
                icon = currency.icon, quantity = currency.quantity }
        end
    end
    return model
end

function Bag.Find(model, bag, slot)
    for _, item in ipairs(model and model.items or {}) do
        if item.bag == bag and item.slot == slot then return item end
    end
end

-- Busca pelo nome sem diferenciar maiúsculas nem acentos; consulta vazia combina com tudo.
function Bag.Query(value)
    return addon.MerchantPresentation.Fold(value or ""):match("^%s*(.-)%s*$")
end
function Bag.Matches(item, query)
    if not query or query == "" then return true end
    return item ~= nil and addon.MerchantPresentation.Fold(item.name or ""):find(query, 1, true) ~= nil
end

-- Linhas da grade: mochila e bolsas comuns numa grade única; a sacola de suprimentos em grupo próprio.
-- Cada linha de espaços tem até `columns` células { bag, slot, item? }.
function Bag.Lines(model, columns)
    columns = integer(columns, 1) and columns or Bag.COLUMNS
    local lines = {}
    local function grid(reagent)
        local row
        for _, bag in ipairs(model.bags) do
            if bag.reagent == reagent then
                for slot = 1, bag.size do
                    if not row or #row.cells >= columns then row = { kind = "slots", cells = {} }; lines[#lines + 1] = row end
                    row.cells[#row.cells + 1] = { bag = bag.id, slot = slot, item = Bag.Find(model, bag.id, slot) }
                end
            end
        end
    end
    grid(false)
    if model.reagent.present then
        lines[#lines + 1] = { kind = "group", group = "reagent", free = model.reagent.free }
        grid(true)
    end
    return lines
end

-- Lixo vendável e plano do "Vender lixo": quantidade, valor e aviso quando passa da recompra.
function Bag.Junk(model)
    local list = {}
    for _, item in ipairs(model and model.items or {}) do if item.junk then list[#list + 1] = item end end
    return list
end
function Bag.JunkPlan(model, buybackLimit)
    local list = Bag.Junk(model)
    local value = 0
    for _, item in ipairs(list) do value = value + item.sellPrice * item.count end
    local count = model and model.junkCount or #list
    buybackLimit = buybackLimit or addon.Merchant.MAX_BUYBACK
    return { count = count, value = value, items = list, overflow = count > buybackLimit,
        recoverable = math.min(count, buybackLimit), enabled = model ~= nil and model.junkEnabled and count > 0 }
end

-- Vendas esperadas pelo "Vender lixo": uma por ID de item, somando as pilhas.
function Bag.JunkSales(model)
    local byID, order = {}, {}
    for _, item in ipairs(Bag.Junk(model)) do
        local entry = byID[item.itemID]
        if not entry then
            entry = { itemID = item.itemID, name = item.name, quality = item.quality, quantity = 0, value = 0 }
            byID[item.itemID] = entry; order[#order + 1] = entry
        end
        entry.quantity = entry.quantity + item.count
        entry.value = entry.value + item.sellPrice * item.count
        entry.name = entry.name or item.name
    end
    local result = {}
    for _, entry in ipairs(order) do if entry.name then result[#result + 1] = entry end end
    return result
end
