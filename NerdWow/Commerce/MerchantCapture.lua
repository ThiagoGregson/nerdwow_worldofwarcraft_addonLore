local _, addon = ...
-- Captura do comércio, independente da apresentação: compras feitas na janela da Blizzard também entram.
-- A transação é preparada pelo gancho pós-chamada e só é gravada com evidência do jogo.
local Capture = { Events = { "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_FILTER_ITEM_UPDATE", "MERCHANT_CLOSED",
    "PLAYER_MONEY", "BAG_UPDATE_DELAYED", "CURRENCY_DISPLAY_UPDATE", "UPDATE_INVENTORY_DURABILITY",
    "GET_ITEM_INFO_RECEIVED", "BAG_NEW_ITEMS_UPDATED", "ITEM_LOCK_CHANGED", "BAG_CONTAINER_UPDATE", "BAG_SLOT_FLAGS_UPDATED" }, JUNK_SECONDS = 30 }
addon.MerchantCapture = Capture
local owned = {}
for _, event in ipairs(Capture.Events) do owned[event] = true end
function Capture.New(options)
    local api, session, Merchant = options.API, options.Session, addon.Merchant
    local scheduled, ticking = false, false
    local handle = {}
    local function notice(code, kind, detail) if options.Notice then options.Notice(code, { captureType = kind, detail = detail }) end end
    local function read()
        local raw, code = api.Read()
        if not raw then session.Close(); notice(code or "api_unavailable", "MERCHANT_VIEW"); return end
        local model = Merchant.Snapshot(raw)
        if model then session.Update(model) end
    end
    local function observe()
        if session.Pending() == 0 then return end
        local confirmed, expired = session.Observe(api.Wallet(session.Watched()), api.Now())
        for _, tx in ipairs(confirmed) do
            local id = options.Append(tx.kind, tx.payload)
            if id and options.Recorded then options.Recorded(tx.kind, tx.payload) end
        end
        for _, tx in ipairs(expired) do notice("merchant_unconfirmed", tx.kind) end
    end
    local schedule
    local function tick()
        ticking = false
        observe()
        if session.Pending() > 0 then schedule(1) end
    end
    local function flush()
        scheduled = false
        if session.GetCurrent() then read() end
        observe()
        if session.GetCurrent() and options.Updated then options.Updated() end
        if session.Pending() > 0 then schedule(1) end
    end
    -- Leitura coalescida: vários eventos no mesmo quadro geram uma leitura só.
    -- O relógio de 1 s mantém o prazo das transações mesmo sem novos eventos.
    function schedule(delay)
        if delay and delay > 0 then
            if ticking then return end
            ticking = true
            if not options.Defer(tick, delay) then ticking = false end
            return
        end
        if scheduled then return end
        scheduled = true
        if not options.Defer(flush, 0) then scheduled = false; flush() end
    end
    local function expect(tx, watched)
        local ok = session.Expect(tx, api.Wallet(watched), api.Now())
        if ok then schedule(1) end
    end
    local function watchesFor(item, quantity, cost)
        local watches = {}
        if item.currencyID then watches[#watches + 1] = { kind = "currency", id = item.currencyID, delta = quantity }
        elseif item.itemID then watches[#watches + 1] = { kind = "item", id = item.itemID, delta = quantity } end
        for _, entry in ipairs(cost.currencies or {}) do watches[#watches + 1] = { kind = "currency", id = entry.currencyID, delta = -entry.amount } end
        for _, entry in ipairs(cost.items or {}) do watches[#watches + 1] = { kind = "item", id = entry.itemID, delta = -entry.amount } end
        return watches
    end
    local handlers = {}
    function handlers.Buy(index, quantity)
        local model = session.GetCurrent()
        local item = Merchant.Find(model, index)
        if not item then return end
        quantity = type(quantity) == "number" and quantity > 0 and math.floor(quantity) or item.stack
        local payload = Merchant.Purchase(item, quantity, model.npc, model.location)
        local watches = watchesFor(item, quantity, payload.cost)
        expect({ kind = Merchant.PURCHASE, payload = payload, money = payload.cost.money, watches = watches }, watches)
    end
    function handlers.Buyback(index)
        local model = session.GetCurrent()
        local item = Merchant.Find(model, index, true)
        if not item or not item.itemID or item.price <= 0 then return end
        local watches = { { kind = "item", id = item.itemID, delta = item.quantity } }
        expect({ kind = Merchant.BUYBACK, payload = Merchant.Buyback(item, model.npc, model.location),
            money = item.price, watches = watches }, watches)
    end
    function handlers.Repair(guild)
        local model = session.GetCurrent()
        if not model then return end
        local wallet = api.Wallet()
        local cost = wallet.repairCost or model.repair.cost
        if not cost or cost <= 0 then return end
        guild = guild == true or guild == 1
        expect({ kind = Merchant.REPAIR, payload = Merchant.Repair(cost, guild, model.npc, model.location),
            money = not guild and cost or nil, repairZero = true }, {})
    end
    -- Venda: o gancho pós-chamada lê o item que ainda está no espaço; item sem valor não gera transação.
    local function expectSale(item, quantity, value, method, seconds)
        local model = session.GetCurrent()
        if not model or not item or not item.itemID or not item.name or quantity <= 0 or value <= 0 then return end
        local watches = { { kind = "item", id = item.itemID, delta = -quantity } }
        expect({ kind = Merchant.SALE, payload = Merchant.Sale(item, quantity, value, method, model.npc, model.location),
            income = value, seconds = seconds, watches = watches }, watches)
    end
    function handlers.Sell(bag, slot)
        if not session.GetCurrent() then return end
        local item = api.SlotItem(bag, slot)
        if not item or item.noValue then return end
        local value = (item.sellPrice or 0) * (item.count or 1)
        expectSale(item, item.count or 1, value, "item")
    end
    function handlers.SellJunk()
        if not session.GetCurrent() then return end
        for _, entry in ipairs(api.JunkSales()) do
            expectSale(entry, entry.quantity, entry.value, "junk", Capture.JUNK_SECONDS)
        end
    end
    local function guarded(name)
        return function(...)
            local ok, fault = (options.Try or pcall)(handlers[name], ...)
            if not ok then notice("capture_error", "MERCHANT_" .. name:upper(), fault) end
        end
    end
    function handle.Handle(event)
        if event == "PLAYER_LEAVING_WORLD" then session.Close(); return false end
        if not owned[event] then return false end
        if event == "MERCHANT_SHOW" then
            if not api.Hook({ Buy = guarded("Buy"), Buyback = guarded("Buyback"), Repair = guarded("Repair"),
                Sell = guarded("Sell"), SellJunk = guarded("SellJunk") }) then
                notice("api_unavailable", "MERCHANT_PURCHASE")
            end
            local raw, code = api.Read()
            local model = raw and Merchant.Snapshot(raw)
            if model then session.Open(model) else session.Close(); notice(code or "api_unavailable", "MERCHANT_VIEW") end
            return true
        end
        if event == "MERCHANT_CLOSED" then
            session.Close()
            if session.Pending() > 0 then schedule(0) end
            return true
        end
        if event == "GET_ITEM_INFO_RECEIVED" and not session.GetCurrent() then return true end
        if session.GetCurrent() or session.Pending() > 0 then schedule(0) end
        return true
    end
    function handle.Actions() return handlers end
    return handle
end
