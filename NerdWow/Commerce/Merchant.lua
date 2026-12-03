local _, addon = ...
-- Domínio do comércio: modelo do vendedor, custos, limites, confirmações e tipos do diário.
-- Lua puro: nenhuma leitura da API, de globals de dados ou de relógio.
local Merchant = { MAX_COSTS = 3, MAX_ITEMS = 512, MAX_BUYBACK = 12, HIGH_PRICE = 1500000,
    PURCHASE = "MERCHANT_PURCHASE", BUYBACK = "MERCHANT_BUYBACK", REPAIR = "MERCHANT_REPAIR", SALE = "MERCHANT_SALE",
    SALE_METHODS = { item = true, junk = true } }
addon.Merchant = Merchant
local MAX = 9007199254740991
local function integer(value, minimum, maximum)
    return type(value) == "number" and value >= minimum and value <= (maximum or MAX) and value == math.floor(value)
end
local function positive(value) return integer(value, 1) end
local function text(value) return type(value) == "string" and value ~= "" end
local function boolean(value) return value == true end

local function costList(input)
    local result = {}
    if type(input) ~= "table" then return result end
    for index = 1, Merchant.MAX_COSTS do
        local cost = input[index]
        if type(cost) == "table" and positive(cost.amount) and (positive(cost.currencyID) or positive(cost.itemID)) then
            result[#result + 1] = { currencyID = positive(cost.currencyID) and cost.currencyID or nil,
                itemID = not positive(cost.currencyID) and cost.itemID or nil, amount = cost.amount,
                name = text(cost.name) and cost.name or nil, icon = cost.icon,
                owned = integer(cost.owned, 0) and cost.owned or nil }
        end
    end
    return result
end

-- Normaliza a leitura do adaptador; entradas inválidas são descartadas, nunca inventadas.
function Merchant.Snapshot(raw)
    if type(raw) ~= "table" then return nil, "invalid_merchant" end
    local model = { kind = "merchant", moment = "MERCHANT", npc = raw.npc, location = raw.location,
        money = integer(raw.money, 0) and raw.money or nil, items = {}, buyback = {},
        repair = { available = boolean(raw.canRepair), cost = integer(raw.repairCost, 0) and raw.repairCost or 0,
            guild = boolean(raw.guildRepair), durability = type(raw.durability) == "number"
                and raw.durability >= 0 and raw.durability <= 1 and raw.durability or nil } }
    for index, item in ipairs(type(raw.items) == "table" and raw.items or {}) do
        if index > Merchant.MAX_ITEMS then break end
        if type(item) == "table" and positive(item.index) and text(item.name) then
            local stack = positive(item.stack) and item.stack or 1
            model.items[#model.items + 1] = { index = item.index, itemID = positive(item.itemID) and item.itemID or nil,
                currencyID = positive(item.currencyID) and item.currencyID or nil, name = item.name, icon = item.icon,
                link = text(item.link) and item.link or nil,
                price = integer(item.price, 0) and item.price or 0, stack = stack,
                available = integer(item.available, 0) and item.available or -1,
                usable = item.usable ~= false, purchasable = item.purchasable ~= false,
                maxStack = positive(item.maxStack) and item.maxStack or stack,
                classID = integer(item.classID, 0) and item.classID or nil,
                quality = integer(item.quality, 0, 8) and item.quality or nil,
                costs = costList(item.costs), extended = item.extended == true, refundable = item.refundable == true }
            local entry = model.items[#model.items]
            if #entry.costs > 0 then entry.extended = true end
        end
    end
    for index, item in ipairs(type(raw.buyback) == "table" and raw.buyback or {}) do
        if index > Merchant.MAX_BUYBACK then break end
        if type(item) == "table" and positive(item.index) and text(item.name) then
            model.buyback[#model.buyback + 1] = { index = item.index, itemID = positive(item.itemID) and item.itemID or nil,
                name = item.name, icon = item.icon, price = integer(item.price, 0) and item.price or 0,
                quantity = positive(item.quantity) and item.quantity or 1, usable = item.usable ~= false,
                quality = integer(item.quality, 0, 8) and item.quality or nil }
        end
    end
    return model
end

function Merchant.Find(model, index, buyback)
    for _, item in ipairs(model and (buyback and model.buyback or model.items) or {}) do
        if item.index == index then return item end
    end
end

-- Custo de `quantity` unidades: o preço e as moedas do jogo valem para um lote de `stack` unidades.
function Merchant.Cost(item, quantity)
    quantity = quantity or item.stack
    local cost = { currencies = {}, items = {} }
    if item.price > 0 then cost.money = math.ceil(item.price * quantity / item.stack) end
    for _, entry in ipairs(item.costs) do
        local amount = math.ceil(entry.amount * quantity / item.stack)
        local list = entry.currencyID and cost.currencies or cost.items
        list[#list + 1] = { currencyID = entry.currencyID, itemID = entry.itemID, amount = amount, name = entry.name }
    end
    return cost
end

-- Maior quantidade comprável de uma vez: pilha por compra, dinheiro, custos em moeda/itens e estoque.
-- O resultado é múltiplo do lote do vendedor; zero quando nada pode ser comprado.
function Merchant.Limit(item, money)
    if not item or not item.purchasable or item.available == 0 then return 0 end
    local limit = math.max(item.maxStack, item.stack)
    if item.price > 0 then
        if not integer(money, 0) then return 0 end
        limit = math.min(limit, math.floor(money / (item.price / item.stack)))
    end
    for _, entry in ipairs(item.costs) do
        if entry.owned then limit = math.min(limit, math.floor(entry.owned / (entry.amount / item.stack))) end
    end
    if item.available > 0 then limit = math.min(limit, item.available * item.stack) end
    return math.max(0, math.floor(limit / item.stack) * item.stack)
end

function Merchant.Affordable(item, money) return Merchant.Limit(item, money) >= item.stack end

-- Compras com moeda especial, itens de custo ou total alto pedem confirmação dentro da janela.
function Merchant.NeedsConfirmation(item, quantity)
    if item.extended or #item.costs > 0 then return true end
    local cost = Merchant.Cost(item, quantity)
    return (cost.money or 0) >= Merchant.HIGH_PRICE
end

function Merchant.Clamp(item, quantity, money)
    local limit = Merchant.Limit(item, money)
    if limit < item.stack then return 0 end
    quantity = math.floor((tonumber(quantity) or item.stack) / item.stack) * item.stack
    return math.max(item.stack, math.min(limit, quantity))
end

-- Transações do diário -------------------------------------------------------------------------
local function snapshotNPC(npc)
    if npc == nil then return nil end
    return addon.QuestDialogue.SnapshotNPC(npc)
end
local function snapshotLocation(location)
    if location == nil then return nil end
    return addon.QuestDialogue.SnapshotLocation(location)
end
local function context(payload, npc, location)
    payload.npc = snapshotNPC(npc)
    payload.location = snapshotLocation(location)
    return payload
end

function Merchant.Purchase(item, quantity, npc, location)
    local cost = Merchant.Cost(item, quantity)
    if #cost.currencies == 0 then cost.currencies = nil end
    if #cost.items == 0 then cost.items = nil end
    if not cost.money and not cost.currencies and not cost.items then cost.money = 0 end
    return context({ item = { name = item.name, itemID = not item.currencyID and item.itemID or nil,
        currencyID = item.currencyID, quality = item.quality }, quantity = quantity, cost = cost }, npc, location)
end

function Merchant.Buyback(item, npc, location)
    return context({ item = { name = item.name, itemID = item.itemID, quality = item.quality },
        quantity = item.quantity, cost = { money = item.price } }, npc, location)
end

function Merchant.Repair(cost, guild, npc, location)
    return context({ cost = { money = cost }, funds = guild and "guild" or "player" }, npc, location)
end

-- Venda de uma pilha (clique direito numa bolsa) ou pelo "Vender lixo"; `value` é o valor recebido.
function Merchant.Sale(item, quantity, value, method, npc, location)
    return context({ item = { name = item.name, itemID = item.itemID, quality = item.quality }, quantity = quantity,
        value = { money = value }, method = method }, npc, location)
end

function Merchant.IsEvent(kind)
    return kind == Merchant.PURCHASE or kind == Merchant.BUYBACK or kind == Merchant.REPAIR or kind == Merchant.SALE
end

local function validCosts(list, field, path)
    if list == nil then return {} end
    if type(list) ~= "table" then return nil, path end
    local count = 0
    for key in pairs(list) do
        if not integer(key, 1, Merchant.MAX_COSTS) then return nil, path end
        count = count + 1
    end
    local result = {}
    for index = 1, count do
        local entry = list[index]
        local where = path .. "[" .. index .. "]"
        if type(entry) ~= "table" then return nil, where end
        if not positive(entry[field]) then return nil, where .. "." .. field end
        if not positive(entry.amount) then return nil, where .. ".amount" end
        if entry.name ~= nil and type(entry.name) ~= "string" then return nil, where .. ".name" end
        result[index] = { [field] = entry[field], amount = entry.amount, name = entry.name }
    end
    return result
end

-- Fotografia validada dos campos conhecidos; campos desconhecidos são descartados na escrita.
function Merchant.Validate(kind, payload)
    if type(payload) ~= "table" then return nil, "payload" end
    local result = {}
    if payload.npc ~= nil then
        local npc, field = addon.QuestDialogue.SnapshotNPC(payload.npc)
        if not npc then return nil, field end
        result.npc = npc
    end
    if payload.location ~= nil then
        local location, field = addon.QuestDialogue.SnapshotLocation(payload.location)
        if not location then return nil, field end
        result.location = location
    end
    if kind == Merchant.SALE then
        local item = payload.item
        if type(item) ~= "table" then return nil, "payload.item" end
        if not text(item.name) then return nil, "payload.item.name" end
        if not positive(item.itemID) then return nil, "payload.item.itemID" end
        if item.quality ~= nil and not integer(item.quality, 0, 8) then return nil, "payload.item.quality" end
        if not positive(payload.quantity) then return nil, "payload.quantity" end
        if type(payload.value) ~= "table" or not positive(payload.value.money) then return nil, "payload.value.money" end
        if not Merchant.SALE_METHODS[payload.method] then return nil, "payload.method" end
        result.item = { itemID = item.itemID, name = item.name, quality = item.quality }
        result.quantity, result.value, result.method = payload.quantity, { money = payload.value.money }, payload.method
        return result
    end
    local cost = payload.cost
    if type(cost) ~= "table" then return nil, "payload.cost" end
    if kind == Merchant.REPAIR then
        if not positive(cost.money) then return nil, "payload.cost.money" end
        if payload.funds ~= "player" and payload.funds ~= "guild" then return nil, "payload.funds" end
        result.cost = { money = cost.money }; result.funds = payload.funds
        return result
    end
    local item = payload.item
    if type(item) ~= "table" then return nil, "payload.item" end
    if not text(item.name) then return nil, "payload.item.name" end
    if item.quality ~= nil and not integer(item.quality, 0, 8) then return nil, "payload.item.quality" end
    if not positive(payload.quantity) then return nil, "payload.quantity" end
    result.item = { name = item.name, quality = item.quality }
    result.quantity = payload.quantity
    if kind == Merchant.BUYBACK then
        if not positive(item.itemID) or item.currencyID ~= nil then return nil, "payload.item.itemID" end
        if not positive(cost.money) then return nil, "payload.cost.money" end
        result.item.itemID = item.itemID; result.cost = { money = cost.money }
        return result
    end
    if kind ~= Merchant.PURCHASE then return nil, "type" end
    if positive(item.itemID) == positive(item.currencyID) then return nil, "payload.item.itemID" end
    if item.itemID ~= nil and not positive(item.itemID) then return nil, "payload.item.itemID" end
    if item.currencyID ~= nil and not positive(item.currencyID) then return nil, "payload.item.currencyID" end
    result.item.itemID, result.item.currencyID = item.itemID, item.currencyID
    if cost.money ~= nil and not integer(cost.money, 0) then return nil, "payload.cost.money" end
    local currencies, failure = validCosts(cost.currencies, "currencyID", "payload.cost.currencies")
    if not currencies then return nil, failure end
    local items
    items, failure = validCosts(cost.items, "itemID", "payload.cost.items")
    if not items then return nil, failure end
    if cost.money == nil and #currencies == 0 and #items == 0 then return nil, "payload.cost" end
    result.cost = { money = cost.money, currencies = #currencies > 0 and currencies or nil, items = #items > 0 and items or nil }
    return result
end
