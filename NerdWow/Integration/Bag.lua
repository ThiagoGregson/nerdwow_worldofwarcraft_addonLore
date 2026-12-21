local _, addon = ...
-- Única leitura das APIs de bolsa (12.1.5) e das ações oficiais de bolsa.
-- Toda leitura passa pela barreira de valores secretos; API ausente devolve nil, sem erro de Lua.
local API = {}
addon.BagAPI = API
local BACKPACK_ICON = "Interface\\Buttons\\Button-Backpack-Up"
local TEMPLATE = "ContainerFrameItemButtonTemplate"
local function global(name) return rawget(_G, name) end
local function reader() return addon.DialogueAPI.Reader() end
local function namespace(name, field)
    local space = global(name)
    return type(space) == "table" and space[field] or nil
end
local function enum(group, field, fallback)
    local space = global("Enum")
    local values = type(space) == "table" and space[group]
    local value = type(values) == "table" and values[field]
    return type(value) == "number" and value or fallback
end

function API.Available()
    return type(namespace("C_Container", "GetContainerNumSlots")) == "function"
        and type(namespace("C_Container", "GetContainerItemInfo")) == "function"
end

-- Bolsas na ordem do jogo: mochila, quatro bolsas e a sacola de suprimentos.
function API.BagIDs()
    local constants = global("Constants")
    local inventory = type(constants) == "table" and constants.InventoryConstants
    local count = type(inventory) == "table" and type(inventory.NumBagSlots) == "number" and inventory.NumBagSlots or 4
    local ids = {}
    local first = enum("BagIndex", "Backpack", 0)
    for id = first, first + count do ids[#ids + 1] = id end
    ids[#ids + 1] = enum("BagIndex", "ReagentBag", addon.Bag.REAGENT)
    return ids
end

local function bagIcon(r, id)
    if id == enum("BagIndex", "Backpack", 0) then return BACKPACK_ICON end
    local toInventory, texture = namespace("C_Container", "ContainerIDToInventoryID"), global("GetInventoryItemTexture")
    if type(toInventory) ~= "function" or type(texture) ~= "function" then return nil end
    local slot = r.Number(r.Call(toInventory, id), 1)
    return slot and r.Plain(r.Call(texture, "player", slot)) or nil
end
local function excludesJunk(r, id)
    if id == enum("BagIndex", "Backpack", 0) then
        return r.Boolean(r.Call(namespace("C_Container", "GetBackpackSellJunkDisabled"))) == true
    end
    local flag = enum("BagSlotFlags", "ExcludeJunkSell", 64)
    return r.Boolean(r.Call(namespace("C_Container", "GetBagSlotFlag"), id, flag)) == true
end
local function itemDetails(r, entry, link)
    local instant = namespace("C_Item", "GetItemInfoInstant")
    if type(instant) == "function" then
        local _, _, _, _, _, classID = r.Call(instant, entry.itemID)
        entry.classID = r.Number(classID, 0)
    end
    local info = namespace("C_Item", "GetItemInfo")
    if link and type(info) == "function" then
        -- O preço de venda é o 11º retorno; r.Call devolve só os oito primeiros.
        entry.sellPrice = r.Number((r.Call(function() return (select(11, info(link))) end)), 0)
    end
    local level = namespace("C_Item", "GetDetailedItemLevelInfo")
    if link and addon.Bag.EQUIPMENT[entry.classID or -1] and type(level) == "function" then
        entry.level = r.Number((r.Call(level, link)), 1)
    end
end

-- Um espaço: leitura usada pela bolsa e pela captura da venda (o item ainda está na bolsa no gancho).
function API.ReadSlot(bag, slot, r)
    r = r or reader()
    local info = r.Table(r.Call(namespace("C_Container", "GetContainerItemInfo"), bag, slot))
    if not info then return nil end
    local entry = { itemID = r.Number(info.itemID, 1), name = r.String(info.itemName), icon = r.Plain(info.iconFileID),
        count = r.Number(info.stackCount, 1), quality = r.Number(info.quality, 0, 8), link = r.String(info.hyperlink),
        noValue = r.Boolean(info.hasNoValue) == true, locked = r.Boolean(info.isLocked) == true }
    if not entry.itemID then return nil end
    if not entry.name and entry.link then entry.name = entry.link:match("%[(.-)%]") end
    itemDetails(r, entry, entry.link)
    local isNew = namespace("C_NewItems", "IsNewItem")
    entry.isNew = type(isNew) == "function" and r.Boolean(r.Call(isNew, bag, slot)) == true
    return entry
end

-- Itens novos (0.56.3 e 0.56.4; Dev/Bolsa-e-Comércio.md, "Itens novos"): a marca do jogo e a chave do item da casa.
function API.IsNewItem(bag, slot)
    local isNew = namespace("C_NewItems", "IsNewItem")
    if type(isNew) ~= "function" then return false end
    local r = reader()
    return r.Boolean(r.Call(isNew, bag, slot)) == true
end
function API.RemoveNewItem(bag, slot)
    local remove = namespace("C_NewItems", "RemoveNewItem")
    if type(remove) == "function" then remove(bag, slot) end
end
-- Chave do item da casa, para lembrar os itens já vistos: o GUID (C_Item.GetItemGUID pelo ItemLocation da casa), sem
-- o prefixo "Item-". Sem GUID, a reserva estável "L" .. itemString .. "@bolsa:casa": vale enquanto o item ficar na
-- mesma casa (o item visto que muda de casa pode voltar a brilhar, se o jogo ainda o marcar). Devolve a chave e se ela é
-- GUID. nil: casa vazia ou API ausente.
local function locationOf(bag, slot)
    local location = global("ItemLocation")
    if type(location) ~= "table" or type(location.CreateFromBagAndSlot) ~= "function" then return nil end
    return location:CreateFromBagAndSlot(bag, slot)
end
-- 0.57.1: o cliente dá GUID de item (C_Item.GetItemGUID e ItemLocation). Com ele, casa ocupada sem GUID é item ainda
-- carregando: a poda espera, e o brilho de item novo também (BagButtons, "espera do GUID").
function API.HasGuids()
    return type(namespace("C_Item", "GetItemGUID")) == "function" and type(namespace("C_Item", "DoesItemExist")) == "function"
        and locationOf(0, 1) ~= nil
end
function API.ItemKey(bag, slot)
    local r = reader()
    local exists, guidOf = namespace("C_Item", "DoesItemExist"), namespace("C_Item", "GetItemGUID")
    local location = locationOf(bag, slot)
    if location and type(exists) == "function" and type(guidOf) == "function" and r.Boolean(r.Call(exists, location)) == true then
        local guid = r.String(r.Call(guidOf, location))
        if guid then return (guid:gsub("^Item%-", "")), true end
    end
    local info = r.Table(r.Call(namespace("C_Container", "GetContainerItemInfo"), bag, slot))
    local itemString = info and addon.AccountInventory.ItemString(r.String(info.hyperlink))
    if not itemString then return nil end
    return "L" .. itemString .. "@" .. bag .. ":" .. slot, false
end
-- Chaves de todas as casas ocupadas das bolsas do personagem (poda dos itens vistos). complete = false quando alguma
-- casa ocupada ficou sem GUID com a API de GUID presente (item ainda carregando): a poda espera a próxima leitura.
function API.ItemKeys()
    if not API.Available() then return nil, false end
    local r = reader()
    local numSlots, info = namespace("C_Container", "GetContainerNumSlots"), namespace("C_Container", "GetContainerItemInfo")
    local guids = API.HasGuids()
    local keys, complete = {}, true
    for _, id in ipairs(API.BagIDs()) do
        local size = r.Number(r.Call(numSlots, id), 0) or 0
        for slot = 1, math.min(size, addon.Bag.MAX_SLOTS) do
            if r.Table(r.Call(info, id, slot)) then
                local key, isGuid = API.ItemKey(id, slot)
                if key then keys[key] = true end
                if not key or (guids and not isGuid) then complete = false end
            end
        end
    end
    return keys, complete
end

-- 0.55.0: assinatura do conteúdo das casas (link, pilha, trava e item novo de cada casa), sem montar o modelo. A janela
-- Bolsas e profissões compara com a anterior: evento sem mudança real não redesenha. nil quando a API falta.
function API.Signature()
    if not API.Available() then return nil end
    local numSlots, info = namespace("C_Container", "GetContainerNumSlots"), namespace("C_Container", "GetContainerItemInfo")
    local isNew = namespace("C_NewItems", "IsNewItem")
    local r = reader()
    local parts = {}
    for _, id in ipairs(API.BagIDs()) do
        local size = r.Number(r.Call(numSlots, id), 0) or 0
        parts[#parts + 1] = id .. "#" .. size
        for slot = 1, math.min(size, addon.Bag.MAX_SLOTS) do
            local e = r.Table(r.Call(info, id, slot))
            if e then
                local fresh = type(isNew) == "function" and r.Boolean(r.Call(isNew, id, slot)) == true
                parts[#parts + 1] = slot .. "=" .. tostring(r.String(e.hyperlink) or r.Number(e.itemID, 1) or "?") .. "x"
                    .. tostring(r.Number(e.stackCount, 1) or 1) .. (r.Boolean(e.isLocked) == true and "L" or "")
                    .. (fresh and "N" or "")
            end
        end
    end
    return table.concat(parts, ";")
end

-- Leitura completa das bolsas equipadas; nil quando a API falta.
function API.Read()
    if not API.Available() then return nil, "api_unavailable" end
    local r = reader()
    local raw = { bags = {}, currencies = {}, money = r.Number(r.Call(global("GetMoney")), 0) }
    raw.owner = r.String(r.Call(global("UnitName"), "player"))
    local numSlots, numFree, bagName = namespace("C_Container", "GetContainerNumSlots"),
        namespace("C_Container", "GetContainerNumFreeSlots"), namespace("C_Container", "GetBagName")
    for _, id in ipairs(API.BagIDs()) do
        local size = r.Number(r.Call(numSlots, id), 0)
        if size and size > 0 then
            local bag = { id = id, size = math.min(size, addon.Bag.MAX_SLOTS), slots = {},
                name = r.String(r.Call(bagName, id)), icon = bagIcon(r, id), excludeJunk = excludesJunk(r, id),
                free = r.Number((r.Call(numFree, id)), 0) }
            for slot = 1, bag.size do bag.slots[slot] = API.ReadSlot(id, slot, r) end
            raw.bags[#raw.bags + 1] = bag
        end
    end
    local currency = namespace("C_CurrencyInfo", "GetBackpackCurrencyInfo")
    for index = 1, 3 do
        local info = type(currency) == "function" and r.Table(r.Call(currency, index))
        if not info then break end
        raw.currencies[#raw.currencies + 1] = { name = r.String(info.name), icon = r.Plain(info.iconFileID),
            quantity = r.Number(info.quantity, 0) }
    end
    raw.junkCount = API.JunkCount(r)
    raw.junkEnabled = API.JunkEnabled(r)
    return raw, r.Issue()
end

function API.JunkCount(r)
    r = r or reader()
    local fn = namespace("C_MerchantFrame", "GetNumJunkItems")
    if type(fn) ~= "function" then return nil end
    return r.Number(r.Call(fn), 0)
end
function API.JunkEnabled(r)
    r = r or reader()
    local fn = namespace("C_MerchantFrame", "IsSellAllJunkEnabled")
    if type(fn) ~= "function" then return false end
    return r.Boolean(r.Call(fn)) == true
end
function API.InCombat()
    local fn = global("InCombatLockdown")
    if type(fn) ~= "function" then return true end
    local r = reader()
    local state = r.Plain(r.Call(fn))
    return state == true or state == 1 or r.Issue() ~= nil
end

local function invoke(space, name, ...)
    local fn = namespace(space, name)
    if type(fn) ~= "function" then error("interaction_unavailable") end
    fn(...)
end
-- Mesmas funções dos botões da Blizzard: organizar e vender todo o lixo.
function API.Sort()
    local sentinel = addon.SentinelAPI
    if API.InCombat() then
        if sentinel then pcall(sentinel.Sorted, "combat") end
        return false
    end
    if sentinel then pcall(sentinel.Sorted, "start") end
    invoke("C_Container", "SortBags")
    return true
end
function API.SellJunk() invoke("C_MerchantFrame", "SellAllJunkItems") end

-- Botão de item com o template nativo das bolsas. O pai é um suporte com SetID(bagID);
-- o botão recebe SetID(slot). Nenhum campo Lua é gravado no botão (ver Bolsa.md).
function API.CreateItemButton(holder)
    if API.InCombat() then return nil end
    return CreateFrame("ItemButton", nil, holder, TEMPLATE)
end

-- Usa as mesmas categorias e a mesma elegibilidade do menu da Blizzard.
function API.ShowAssignments(owner, id)
    if API.InCombat() or not MenuUtil or not ContainerFrame_CanContainerUseFilterMenu
        or not ContainerFrameUtil_EnumerateBagGearFilters or not ContainerFrame_CanContainerUseFilterMenu(id) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(BAG_FILTER_ASSIGN_TO)
        for _, flag in ContainerFrameUtil_EnumerateBagGearFilters() do
            local function selected() return C_Container.GetBagSlotFlag(id, flag) end
            root:CreateCheckbox(BAG_FILTER_LABELS[flag], selected, function()
                if not API.InCombat() then C_Container.SetBagSlotFlag(id, flag, not selected()) end
            end):SetResponse(MenuResponse.Close)
        end
    end)
end

function API.ShowBagTooltip(owner, caption)
    local tip = global("GameTooltip")
    if not tip then return end
    tip:SetOwner(owner, "ANCHOR_TOP"); tip:SetText(caption, 1, 1, 1); tip:Show()
end
function API.HideTooltip(owner)
    local tip = global("GameTooltip")
    if tip and tip:IsOwned(owner) then tip:Hide() end
end
