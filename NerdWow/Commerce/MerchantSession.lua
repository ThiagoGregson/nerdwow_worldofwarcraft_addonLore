local _, addon = ...
-- Sessão do vendedor: modelo atual e livro de transações pendentes.
-- Uma transação só é confirmada por evidência do jogo dentro do prazo; sem evidência, é descartada.
-- Lua puro: o relógio e a carteira chegam como argumentos.
local Session = { PENDING_LIMIT = 128, PENDING_SECONDS = 10 }
addon.MerchantSession = Session
local function key(watch) return watch.kind .. ":" .. tostring(watch.id) end
function Session.New()
    local s, current, pending, baseMoney = {}, nil, {}, nil
    function s.Open(model) current = model end
    function s.Update(model) if current then current = model end end
    function s.Close() current = nil end
    function s.GetCurrent() return current end
    function s.Pending() return #pending end
    -- Identificadores que a carteira precisa ler para julgar as transações pendentes.
    function s.Watched()
        local result, seen = {}, {}
        for _, tx in ipairs(pending) do
            for _, watch in ipairs(tx.watches or {}) do
                local id = key(watch)
                if not seen[id] then seen[id] = true; result[#result + 1] = { kind = watch.kind, id = watch.id } end
            end
        end
        return result
    end
    -- tx = { kind, payload, money?, income?, seconds?, watches? = {{kind="item"|"currency", id, delta}}, repairZero? }
    -- Venda (`income`): exige a queda do item e a entrada de pelo menos `income` no dinheiro desde a chamada.
    -- wallet = { money?, counts = { ["item:ID"]=n, ["currency:ID"]=n }, repairCost? }, lida logo após a chamada.
    function s.Expect(tx, wallet, now)
        if type(now) ~= "number" or type(tx) ~= "table" then return false end
        wallet = wallet or {}
        local dropped
        if #pending >= Session.PENDING_LIMIT then dropped = table.remove(pending, 1) end
        if #pending == 0 then baseMoney = wallet.money end
        local watches = {}
        for _, watch in ipairs(tx.watches or {}) do
            local before = wallet.counts and wallet.counts[key(watch)]
            if type(before) == "number" and watch.delta ~= 0 then
                -- Transações iguais ainda pendentes somam: a segunda compra espera o efeito das duas.
                local same = 0
                for _, other in ipairs(pending) do
                    for _, previous in ipairs(other.watches or {}) do
                        if key(previous) == key(watch) and (previous.delta > 0) == (watch.delta > 0) then same = same + previous.delta end
                    end
                end
                watches[#watches + 1] = { kind = watch.kind, id = watch.id, delta = watch.delta, target = before + same + watch.delta }
            end
        end
        tx.watches = watches
        tx.moneyBefore = wallet.money
        tx.deadline = now + (type(tx.seconds) == "number" and tx.seconds or Session.PENDING_SECONDS)
        pending[#pending + 1] = tx
        return true, dropped
    end
    -- Devolve as transações confirmadas (em ordem) e as vencidas sem evidência.
    function s.Observe(wallet, now)
        wallet = wallet or {}
        local confirmed, expired, keep = {}, {}, {}
        local moneyOK, need = 0, 0
        if type(baseMoney) == "number" and type(wallet.money) == "number" then
            for index, tx in ipairs(pending) do
                need = need + (tx.money or 0)
                if (tx.money or 0) > 0 and baseMoney - wallet.money >= need - math.max(1, need * .01) then moneyOK = index end
            end
        end
        local function watched(tx)
            for _, watch in ipairs(tx.watches or {}) do
                local count = wallet.counts and wallet.counts[key(watch)]
                if type(count) == "number" and (watch.delta > 0 and count >= watch.target or watch.delta < 0 and count <= watch.target) then
                    return true
                end
            end
            return false
        end
        -- Compras pendentes podem gastar o que a venda trouxe: entram como desconto na prova da venda.
        local spending = 0
        for _, tx in ipairs(pending) do spending = spending + math.max(0, tx.money or 0) end
        for index, tx in ipairs(pending) do
            local ok
            if tx.income then
                -- Usar um item com o vendedor aberto também o consome: só a entrada de dinheiro prova a venda.
                ok = #(tx.watches or {}) > 0 and watched(tx) and type(tx.moneyBefore) == "number" and type(wallet.money) == "number"
                    and wallet.money - tx.moneyBefore + spending >= tx.income - math.max(1, tx.income * .01)
            else
                ok = index <= moneyOK and (tx.money or 0) > 0 or watched(tx)
                if not ok and tx.repairZero and wallet.repairCost == 0 then ok = true end
            end
            if ok then
                confirmed[#confirmed + 1] = tx
                if type(baseMoney) == "number" then baseMoney = baseMoney - (tx.money or 0) + (tx.income or 0) end
            elseif type(now) == "number" and now > tx.deadline then expired[#expired + 1] = tx
            else keep[#keep + 1] = tx end
        end
        pending = keep
        if #pending == 0 then baseMoney = nil end
        return confirmed, expired
    end
    return s
end
