local _, addon = ...
-- Única leitura das APIs de comerciante (12.1.5) e das ações oficiais.
-- Toda leitura passa pela barreira de valores secretos; API ausente devolve nil, sem erro de Lua.
local API = {}
addon.MerchantAPI = API
local MAX_COST = 3
local hooked = false
local function global(name) return rawget(_G, name) end
local function reader() return addon.DialogueAPI.Reader() end
local function namespace(name, field)
    local space = global(name)
    return type(space) == "table" and space[field] or nil
end
local REQUIRED = { "GetMerchantNumItems", "BuyMerchantItem", "CloseMerchant", "GetMoney" }
function API.Available()
    for _, name in ipairs(REQUIRED) do if type(global(name)) ~= "function" then return false end end
    return type(namespace("C_MerchantFrame", "GetItemInfo")) == "function"
end
function API.Now()
    local fn = global("GetTime")
    if type(fn) ~= "function" then return nil end
    local r = reader()
    local value = r.Plain(r.Call(fn))
    return type(value) == "number" and value or nil
end
function API.Location() return addon.Wow.ReadLocation() end

local function itemInstant(r, value)
    local fn = namespace("C_Item", "GetItemInfoInstant")
    if value == nil or type(fn) ~= "function" then return nil end
    local itemID, _, _, _, icon, classID = r.Call(fn, value)
    return r.Number(itemID, 1), r.Plain(icon), r.Number(classID, 0)
end
local function quality(r, itemID)
    local fn = namespace("C_Item", "GetItemQualityByID")
    if not itemID or type(fn) ~= "function" then return nil end
    return r.Number(r.Call(fn, itemID), 0, 8)
end
local function itemCount(r, id)
    local fn = namespace("C_Item", "GetItemCount")
    if type(fn) ~= "function" then return nil end
    return r.Number(r.Call(fn, id, false, false, true), 0)
end
local function currencyCount(r, id)
    local fn = namespace("C_CurrencyInfo", "GetCurrencyInfo")
    if type(fn) ~= "function" then return nil end
    local info = r.Table(r.Call(fn, id))
    return info and r.Number(info.quantity, 0) or nil
end
local function currencyFromLink(r, link)
    local fn = namespace("C_CurrencyInfo", "GetCurrencyIDFromLink")
    if not link or type(fn) ~= "function" then return nil end
    return r.Number(r.Call(fn, link), 1)
end

local function readCosts(r, index)
    local costs = {}
    local fn = global("GetMerchantItemCostItem")
    if type(fn) ~= "function" then return costs end
    for slot = 1, MAX_COST do
        local icon, amount, link, currencyName = r.Call(fn, index, slot)
        amount, link, currencyName = r.Number(amount, 1), r.String(link), r.String(currencyName)
        if amount and link then
            local entry = { amount = amount, icon = r.Plain(icon) }
            if currencyName then
                entry.currencyID = currencyFromLink(r, link); entry.name = currencyName
                entry.owned = entry.currencyID and currencyCount(r, entry.currencyID)
            else
                entry.itemID = itemInstant(r, link)
                entry.name = link:match("%[(.-)%]")
                entry.owned = itemCount(r, link)
            end
            if entry.currencyID or entry.itemID then costs[#costs + 1] = entry end
        end
    end
    return costs
end

local function durability(r)
    local fn = global("GetInventoryItemDurability")
    if type(fn) ~= "function" then return nil end
    local current, maximum = 0, 0
    for slot = 1, 19 do
        local value, top = r.Call(fn, slot)
        value, top = r.Number(value, 0), r.Number(top, 1)
        if value and top then current, maximum = current + math.min(value, top), maximum + top end
    end
    if maximum == 0 then return nil end
    return current / maximum
end

-- Leitura completa do vendedor aberto; nil quando o vendedor não está aberto ou a API falta.
function API.Read()
    if not API.Available() then return nil, "api_unavailable" end
    local r = reader()
    local count = r.Number(r.Call(global("GetMerchantNumItems")), 0)
    if not count then return nil, r.Issue() or "api_unavailable" end
    local raw = { npc = addon.DialogueAPI.ReadNPC(r), location = API.Location(), items = {}, buyback = {},
        money = r.Number(r.Call(global("GetMoney")), 0) }
    local getInfo, getLink, getMaxStack = namespace("C_MerchantFrame", "GetItemInfo"), global("GetMerchantItemLink"),
        global("GetMerchantItemMaxStack")
    local getID, refundable = global("GetMerchantItemID"), namespace("C_MerchantFrame", "IsMerchantItemRefundable")
    for index = 1, math.min(count, addon.Merchant.MAX_ITEMS) do
        local info = r.Table(r.Call(getInfo, index))
        if info then
            local link = r.String(r.Call(getLink, index))
            local itemID = r.Number(r.Call(getID, index), 1)
            local _, _, classID = itemInstant(r, itemID or link)
            local item = { index = index, name = r.String(info.name), icon = r.Plain(info.texture), link = link,
                itemID = itemID, currencyID = r.Number(info.currencyID, 1), price = r.Number(info.price, 0),
                stack = r.Number(info.stackCount, 1), available = r.Number(info.numAvailable, -1),
                usable = r.Boolean(info.isUsable), purchasable = r.Boolean(info.isPurchasable),
                extended = r.Boolean(info.hasExtendedCost) == true, maxStack = r.Number(r.Call(getMaxStack, index), 1),
                classID = classID, quality = quality(r, itemID), refundable = r.Boolean(r.Call(refundable, index)) == true }
            if item.extended then item.costs = readCosts(r, index) end
            raw.items[#raw.items + 1] = item
        end
    end
    local buybackCount = r.Number(r.Call(global("GetNumBuybackItems")), 0) or 0
    local buybackInfo, buybackID = global("GetBuybackItemInfo"), namespace("C_MerchantFrame", "GetBuybackItemID")
    for index = 1, math.min(buybackCount, addon.Merchant.MAX_BUYBACK) do
        local name, icon, price, quantity, _, usable = r.Call(buybackInfo, index)
        local itemID = r.Number(r.Call(buybackID, index), 1)
        raw.buyback[#raw.buyback + 1] = { index = index, name = r.String(name), icon = r.Plain(icon),
            price = r.Number(price, 0), quantity = r.Number(quantity, 1), usable = r.Boolean(usable),
            itemID = itemID, quality = quality(r, itemID) }
    end
    raw.canRepair = r.Boolean(r.Call(global("CanMerchantRepair"))) == true
    if raw.canRepair then
        raw.repairCost = r.Number((r.Call(global("GetRepairAllCost"))), 0)
        raw.guildRepair = r.Boolean(r.Call(global("CanGuildBankRepair"))) == true
        raw.durability = durability(r)
    end
    return raw, r.Issue()
end

-- Carteira para julgar evidências: dinheiro, custo de reparo e contagens observadas.
function API.Wallet(watched)
    local r = reader()
    local wallet = { money = r.Number(r.Call(global("GetMoney")), 0), counts = {} }
    if type(global("GetRepairAllCost")) == "function" then wallet.repairCost = r.Number((r.Call(global("GetRepairAllCost"))), 0) end
    for _, watch in ipairs(watched or {}) do
        local count = watch.kind == "currency" and currencyCount(r, watch.id) or watch.kind == "item" and itemCount(r, watch.id)
        if count then wallet.counts[watch.kind .. ":" .. watch.id] = count end
    end
    return wallet
end

-- Ganchos pós-chamada: observam compras e vendas feitas por qualquer janela, sem alterar a chamada.
-- A venda pelas bolsas passa por C_Container.UseContainerItem (ContainerFrame.lua 12.1.5) e a venda de lixo
-- por C_MerchantFrame.SellAllJunkItems; o gancho em tabela usa a forma hooksecurefunc(tabela, nome, fn).
function API.Hook(handlers)
    if hooked then return true end
    local hook = global("hooksecurefunc")
    if type(hook) ~= "function" then return false end
    for name, handler in pairs({ BuyMerchantItem = handlers.Buy, BuybackItem = handlers.Buyback, RepairAllItems = handlers.Repair }) do
        if type(global(name)) == "function" then hook(name, addon.Performance.Wrap("Merchant.hook."..name,handler)) end
    end
    for _, entry in ipairs({ { "C_Container", "UseContainerItem", handlers.Sell },
        { "C_MerchantFrame", "SellAllJunkItems", handlers.SellJunk } }) do
        local space = global(entry[1])
        if entry[3] and type(space) == "table" and type(space[entry[2]]) == "function" then hook(space, entry[2], addon.Performance.Wrap("Merchant.hook."..entry[2],entry[3])) end
    end
    hooked = true
    return true
end

-- Item de um espaço da bolsa, lido no gancho da venda (o item ainda está na bolsa).
function API.SlotItem(bag, slot)
    local bagAPI = addon.BagAPI
    if not bagAPI or type(bag) ~= "number" or type(slot) ~= "number" then return nil end
    return bagAPI.ReadSlot(bag, slot)
end
-- Lixo vendável agora, agrupado por ID, para o "Vender lixo".
function API.JunkSales()
    local bagAPI = addon.BagAPI
    if not bagAPI then return {} end
    local raw = bagAPI.Read()
    local model = raw and addon.Bag.Snapshot(raw)
    return model and addon.Bag.JunkSales(model) or {}
end

local function invoke(name, ...)
    local fn = global(name)
    if type(fn) ~= "function" then error("interaction_unavailable") end
    fn(...)
end
function API.Buy(index, quantity) invoke("BuyMerchantItem", index, quantity) end
function API.Buyback(index) invoke("BuybackItem", index) end
function API.Repair(guild) invoke("RepairAllItems", guild == true) end
function API.Close() invoke("CloseMerchant") end

-- Shift+clique abre a escolha de quantidade, como na janela da Blizzard.
function API.ShiftDown()
    local fn = global("IsShiftKeyDown")
    if type(fn) ~= "function" then return false end
    local r = reader()
    return r.Plain(r.Call(fn)) == true
end

-- Dica nativa do jogo para o item do vendedor ou da recompra.
function API.ShowTooltip(owner, index, buyback)
    local tip = global("GameTooltip")
    if not tip then return end
    tip:SetOwner(owner, "ANCHOR_RIGHT")
    if buyback then tip:SetBuybackItem(index) else tip:SetMerchantItem(index) end
    tip:Show()
end
function API.HideTooltip(owner)
    local tip = global("GameTooltip")
    if tip and tip:IsOwned(owner) then tip:Hide() end
end
