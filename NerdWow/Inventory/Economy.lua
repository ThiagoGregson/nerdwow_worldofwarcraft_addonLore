local _, addon = ...
local Economy = { DAYS = 7, DAY = 86400, STALE = 30 * 86400 }
addon.Economy = Economy

local function equal(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do if not equal(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

function Economy.Day(at) return math.floor(at / Economy.DAY) end

function Economy.History(record, day)
    local points = {}
    local samples = record and record.goldDays or {}
    local oldest = day - Economy.DAYS + 1
    local balance, previous
    for recorded, amount in pairs(samples) do
        if recorded < oldest and (not previous or recorded > previous) then
            balance, previous = amount, recorded
        end
    end
    local first
    for d = oldest, day do
        if samples[d] ~= nil then balance = samples[d] end
        points[#points + 1] = { day = d, gold = balance, observed = samples[d] ~= nil }
        if first == nil then first = balance end
    end
    return points, first and balance - first
end

-- Campo aditivo do personagem. A base antiga abre sem criar valores fictícios.
function Economy.Update(record, snapshot, at, seen)
    local changed = false
    for key, value in pairs(snapshot) do
        if not equal(record[key], value) then
            record[key] = addon.AccountInventory.Copy(value)
            changed = true
        end
    end
    if snapshot.gold ~= nil then
        local day = Economy.Day(at)
        local days = record.goldDays or {}
        if days[day] ~= snapshot.gold then
            days[day] = snapshot.gold
            record.goldDays = days
            changed = true
        end
        local oldest = day - Economy.DAYS + 1
        local baseline
        for d in pairs(days) do
            if d < oldest and (not baseline or d > baseline) then baseline = d end
        end
        for d in pairs(days) do
            if d < oldest and d ~= baseline then days[d] = nil end
        end
    end
    if (changed or seen) and record.seen ~= at then record.seen = at; changed = true end
    return changed
end

function Economy.Closest(reputations)
    local result = {}
    for _, rep in pairs(reputations or {}) do
        if rep.limit > 0 and rep.progress < rep.limit and not rep.inactive then
            result[#result + 1] = rep
        end
    end
    table.sort(result, function(a, b)
        local x, y = a.progress / a.limit, b.progress / b.limit
        if x ~= y then return x > y end
        return a.id < b.id
    end)
    return result[1], result[2], result[3]
end

function Economy.Score(mode, value)
    if not value then return nil end
    if mode == "currencies" then return value.quantity end
    if mode == "reputations" then
        return value.level + (value.limit > 0 and value.progress / value.limit or 0)
    end
    return value
end

function Economy.Columns(characters, mode)
    local columns, byID = {}, {}
    if mode == "gold" then
        columns[1] = { name = "Ouro" }
        for _, char in ipairs(characters) do
            local gold = char.economy.gold
            if gold and (not columns[1].best or gold > columns[1].best) then columns[1].best = gold end
        end
        return columns
    end
    for _, char in ipairs(characters) do
        for id, value in pairs(char.economy[mode] or {}) do
            if not value.shared and not value.inactive then
                local col = byID[id]
                if not col then
                    col = { id = id, name = value.name }
                    byID[id] = col
                    columns[#columns + 1] = col
                end
                local score = Economy.Score(mode, value)
                if not col.best or score > col.best then col.best = score end
            end
        end
    end
    table.sort(columns, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return columns
end
