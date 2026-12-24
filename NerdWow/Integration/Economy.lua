local _, addon = ...
local API = {}
addon.EconomyAPI = API
local Economy = addon.Economy

local DELAY, PLAYED_TIMEOUT = .25, 5
local PLAYED_EVENT = "TIME_PLAYED_MSG"
local EVENTS = {
    PLAYER_MONEY = "gold", ACCOUNT_MONEY = "bank", CURRENCY_DISPLAY_UPDATE = "currencies",
    UPDATE_FACTION = "reputations", MAJOR_FACTION_RENOWN_LEVEL_CHANGED = "reputations",
    PLAYER_EQUIPMENT_CHANGED = "identity", PLAYER_LEVEL_UP = "identity",
    NEUTRAL_FACTION_SELECT_RESULT = "identity",
    PLAYER_SPECIALIZATION_CHANGED = "identity", KNOWN_TITLES_UPDATE = "identity",
    ZONE_CHANGED = "identity", ZONE_CHANGED_NEW_AREA = "identity", ZONE_CHANGED_INDOORS = "identity",
}
local st = {}

local function read(value, kind)
    if issecretvalue and issecretvalue(value) then return nil end
    if type(value) == kind then return value end
end

local function number(value)
    value = read(value, "number")
    if value and value == value and value > -math.huge and value < math.huge then return value end
end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = addon.DiagnosticAPI.Try(fn, ...)
    if ok then return a, b, c end
    addon.DiagnosticAPI.Record("capture","economy_api_failed",a,{stage="economy"})
end

local function combat() return InCombatLockdown and InCombatLockdown() == true end

local function identity()
    local profile = {}
    local spec = C_SpecializationInfo
    local index = spec and number(call(spec.GetSpecialization))
    if index and index > 0 then
        local _, name = call(spec.GetSpecializationInfo, index)
        profile.spec = read(name,"string")
    end
    local title = number(call(GetCurrentTitle))
    if title and title > 0 then profile.title = read(call(GetTitleName,title),"string") end
    local zone = read(call(GetZoneText),"string")
    if zone and zone~="" then profile.zone=zone end
    return profile
end

-- Percorre as listas do jogo mesmo quando o jogador recolheu suas categorias.
-- Os índices são desfeitos em ordem inversa, inclusive se uma leitura falhar.
local function list(size, get, expand, collapse, unpackRow, visit)
    local count = number(call(size))
    if not count then return nil end
    local expanded, result = {}, {}
    local ok = pcall(function()
        local index = 1
        while index <= count do
            local row = read(get(index), "table")
            if row then
                local header, closed = unpackRow(row)
                if header and closed and expand and collapse then
                    expand(index)
                    expanded[#expanded + 1] = index
                    count = size()
                end
                local value = visit(row, index)
                if value then result[value.id] = value end
            end
            index = index + 1
        end
    end)
    for i = #expanded, 1, -1 do
        if not pcall(collapse, expanded[i]) then ok = false end
    end
    if ok then return result end
end

local function currencyRow(info)
    if info.isHeader then return end
    local id, name, quantity = number(info.currencyID), read(info.name, "string"), number(info.quantity)
    if not id or id <= 0 or not name or not quantity then return end
    return { id = id, name = name, quantity = quantity, limit = number(info.maxQuantity) or 0,
        weeklyLimit = number(info.maxWeeklyQuantity) or 0, weekly = number(info.quantityEarnedThisWeek) or 0,
        earned = info.useTotalEarnedForMaxQty and number(info.totalEarned) or nil,
        icon = number(info.iconFileID), shared = info.isAccountWide == true, inactive = info.isTypeUnused == true }
end

local function currencies()
    local c = C_CurrencyInfo
    if not c then return end
    return list(c.GetCurrencyListSize, c.GetCurrencyListInfo,
        c.ExpandCurrencyList and function(i) c.ExpandCurrencyList(i, true) end,
        c.ExpandCurrencyList and function(i) c.ExpandCurrencyList(i, false) end,
        function(info) return info.isHeader, not info.isHeaderExpanded end, currencyRow)
end

local function reputationRow(info, index)
    if info.isHeader and not info.isHeaderWithRep then return end
    local id, name, level = number(info.factionID), read(info.name, "string"), number(info.reaction)
    if not id or id <= 0 or not name or not level then return end
    local low, high, standing = number(info.currentReactionThreshold), number(info.nextReactionThreshold), number(info.currentStanding)
    local limit = low and high and math.max(0, high - low) or 0
    local progress = standing and low and standing - low or 0
    local label = _G["FACTION_STANDING_LABEL" .. level] or tostring(level)
    local major = C_MajorFactions and read(call(C_MajorFactions.GetMajorFactionData, id), "table")
    local friend = C_GossipInfo and read(call(C_GossipInfo.GetFriendshipReputation, id), "table")
    local kind, icon
    if major and number(major.renownLevel) then
        kind = "renown"
        local kit = read(major.textureKit,"string")
        if kit and kit:match("^[%w_%-]+$") then icon="Interface\\Icons\\UI_MajorFaction_"..kit end
        level = major.renownLevel
        label = "Renome " .. level
        limit = number(major.renownLevelThreshold) or 0
        progress = number(major.renownReputationEarned) or 0
        if call(C_MajorFactions.HasMaximumRenown, id) then limit = 0 end
    elseif friend and number(friend.friendshipFactionID) and friend.friendshipFactionID > 0 then
        kind,icon = "friendship",number(friend.texture)
        local ranks = call(C_GossipInfo.GetFriendshipReputationRanks, id)
        level = type(ranks) == "table" and number(ranks.currentLevel) or level
        label = read(friend.reaction, "string") or label
        low, high, standing = number(friend.reactionThreshold), number(friend.nextThreshold), number(friend.standing)
        limit = low and high and math.max(0, high - low) or 0
        progress = low and standing and standing - low or 0
    end
    return { id = id, name = name, label = label, level = level, limit = limit, kind = kind,
        progress = math.max(0, math.min(limit, progress)), shared = info.isAccountWide == true,
        inactive = call(C_Reputation.IsFactionActive, index) == false,
        icon = icon }
end

local function reputations()
    local r = C_Reputation
    if not r then return end
    return list(r.GetNumFactions, r.GetFactionDataByIndex, r.ExpandFactionHeader, r.CollapseFactionHeader,
        function(info) return info.isHeader, info.isCollapsed end, reputationRow)
end

local function restorePlayed()
    for _, frame in ipairs(st.muted or {}) do frame:RegisterEvent(PLAYED_EVENT) end
    st.muted = nil
end

local function requestPlayed()
    if st.requested or combat() or type(RequestTimePlayed) ~= "function" or not GetFramesRegisteredForEvent then return end
    st.requested = true
    st.muted = {}
    -- 12.1.7 imprime diretamente em ChatFrameMixin:SystemEventHandler, fora dos filtros CHAT_MSG.
    -- Removemos apenas a escuta dos quadros nativos até a resposta ou o timeout.
    for _, frame in ipairs({ GetFramesRegisteredForEvent(PLAYED_EVENT) }) do
        if frame == DEFAULT_CHAT_FRAME or (ChatFrameMixin and
            frame.SystemEventHandler == ChatFrameMixin.SystemEventHandler) then
            frame:UnregisterEvent(PLAYED_EVENT)
            st.muted[#st.muted + 1] = frame
        end
    end
    if not pcall(RequestTimePlayed) then restorePlayed() end
    addon.Performance.Timer("Economy.After",C_Timer.After,PLAYED_TIMEOUT, restorePlayed)
end

local function played()
    if not st.played then return end
    local tick = GetTime()
    return { total = st.played.total + math.floor(math.max(0, tick - st.played.at)),
        level = st.played.level + math.floor(math.max(0, tick - st.played.levelAt)) }
end

local function flush(exiting)
    if st.flushing or not st.store or st.store.ReadOnly() then return end
    local me = addon.AccountInventoryAPI.Me()
    local at = number(call(GetServerTime))
    if not me or not at then return end
    st.flushing = true
    local dirty = st.dirty
    st.dirty = {}
    local snapshot = {}
    -- Leituras simples são válidas também no logout. Listas exigem expandir categorias fora de combate.
    if dirty.gold or exiting then snapshot.gold = number(call(GetMoney)) end
    if dirty.identity or exiting then
        local profile=identity()
        if next(profile) or st.hasProfile then snapshot.profile=profile end
        st.hasProfile=next(profile)~=nil
        local _, equipped = call(GetAverageItemLevel)
        snapshot.itemLevel = number(equipped)
        snapshot.race = read(call(UnitRace, "player"), "string")
        snapshot.className = read(call(UnitClass, "player"), "string")
        if st.lastLevel ~= me.level or st.lastFaction ~= me.faction or dirty.enter or exiting then
            st.store.SetCharacter(me.guid, me, at)
        end
        st.lastLevel, st.lastFaction = me.level, me.faction
    end
    if dirty.enter or exiting then snapshot.visited=at end
    if not combat() then
        if dirty.currencies then snapshot.currencies = currencies() end
        if dirty.reputations then snapshot.reputations = reputations() end
    elseif not exiting then
        st.dirty.currencies, st.dirty.reputations = dirty.currencies, dirty.reputations
    end
    if dirty.played or exiting then snapshot.played = played() end
    local changed = st.store.SetEconomy(me.guid, snapshot, at, dirty.enter or exiting)
    if C_Bank and Enum and Enum.BankType and (dirty.bank or exiting) then
        local gold = number(call(C_Bank.FetchDepositedMoney, Enum.BankType.Account))
        changed = st.store.SetWarbandGold(gold) or changed
    end
    st.flushing = false
    if changed and st.listener and not exiting then st.listener() end
end

local function queue()
    if st.queued then return end
    st.queued = true
    addon.Performance.Timer("Economy.After2",C_Timer.After,DELAY, function()
        st.queued = false
        flush()
    end)
end

local function scheduleDay()
    local at = number(call(GetServerTime))
    if not at then return end
    local nextDay = (Economy.Day(at) + 1) * Economy.DAY
    addon.Performance.Timer("Economy.After3",C_Timer.After,math.max(1, nextDay - at), function()
        if not st.entered then return end
        st.dirty.gold = true
        queue()
        scheduleDay()
    end)
end

local function event(_, name, first, second)
    if st.flushing then return end
    if name=="PLAYER_SPECIALIZATION_CHANGED" and first~="player" then return end
    if name == "PLAYER_ENTERING_WORLD" then
        if st.entered then return end
        st.entered, st.requestOnRegen = true, first == true
        st.sessionGold = number(call(GetMoney))
        for _, key in pairs(EVENTS) do st.dirty[key] = true end
        st.dirty.enter = true
        if st.requestOnRegen then requestPlayed() end
        queue()
        scheduleDay()
    elseif name == "PLAYER_LOGOUT" then
        if st.entered then flush(true) end
        st.entered = false
        restorePlayed()
    elseif name == PLAYED_EVENT then
        if st.muted then addon.Performance.Timer("Economy.After4",C_Timer.After,0, restorePlayed) end
        if not number(first) or not number(second) then return end
        local tick = GetTime()
        st.played = { total = first, level = second, at = tick, levelAt = tick }
        st.dirty.played = true
        queue()
    elseif st.entered then
        if name == "PLAYER_REGEN_ENABLED" then
            if st.requestOnRegen then requestPlayed() end
        else
            st.dirty[EVENTS[name]] = true
            if name == "PLAYER_LEVEL_UP" and st.played then
                st.played.level, st.played.levelAt = 0, GetTime()
                st.dirty.played = true
            end
        end
        queue()
    end
end

function API.Initialize(store)
    st = { store = store, dirty = {} }
    if not rawget(_G, "CreateFrame") or not rawget(_G, "C_Timer") or not rawget(_G, "C_CurrencyInfo") then return end
    local frame = CreateFrame("Frame")
    for name in pairs(EVENTS) do frame:RegisterEvent(name) end
    for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_REGEN_ENABLED", PLAYED_EVENT }) do
        frame:RegisterEvent(name)
    end
    frame:SetScript("OnEvent", addon.Performance.Wrap("Economy.OnEvent",event))
end

function API.Listen(fn) st.listener = fn end

function API.Data(includeAccount)
    local at = number(call(GetServerTime)) or 0
    local me = addon.AccountInventoryAPI.Me()
    local data = { characters = {}, at = at, current = me and me.guid, maxLevel = number(call(GetMaxLevelForPlayerExpansion)) }
    if not st.store or st.store.ReadOnly() then return data end
    data.warband = st.store.WarbandGold()
    data.total, data.count, data.complete = st.store.GoldSummary()
    data.loginGold = st.sessionGold
    local cached = {}
    for _, char in ipairs(st.store.Characters()) do
        if char.guid == data.current then
            char.economy = st.store.Economy(char.guid)
            char.economy.played = played() or char.economy.played
            data.me = char
        elseif includeAccount then
            -- Só o personagem ativo recebe gravações ao vivo. Reaproveita as outras fotos enquanto a conta estiver aberta.
            char.economy = st.accountCache and st.accountCache[char.guid] or st.store.Economy(char.guid)
            cached[char.guid] = char.economy
        end
        if includeAccount then data.characters[#data.characters + 1] = char end
    end
    st.accountCache = includeAccount and cached or nil
    return data
end

function API.OpenNative(mode, id)
    if combat() or not ToggleCharacter then return false end
    local tab = mode == "reputations" and "ReputationFrame" or "TokenFrame"
    ToggleCharacter(tab, true)
    local frame = rawget(_G, tab)
    if not frame or not frame:IsVisible() then return false end
    if tab == "TokenFrame" and id and frame.ScrollBox then
        API.FocusCurrency(frame, id)
    end
    return true
end

function API.FocusCurrency(frame, id)
    local box = frame.ScrollBox
    local c = C_CurrencyInfo
    if not (c and box.ScrollToElementDataByPredicate) then return end
    local function find()
        for i = 1, c.GetCurrencyListSize() do
            local info = c.GetCurrencyListInfo(i)
            if info and not info.isHeader and info.currencyID == id then return i, info end
        end
    end
    local index, info = find()
    if not index then
        local opened, parents = {}, {}
        local i = 1
        while i <= c.GetCurrencyListSize() do
            local row = c.GetCurrencyListInfo(i)
            if row then
                local depth = (row.currencyListDepth or 0) + 1
                if row.isHeader then
                    for d = depth, #parents do parents[d] = nil end
                    if not row.isHeaderExpanded then
                        c.ExpandCurrencyList(i, true)
                        opened[#opened + 1] = i
                        parents[depth] = i
                    else
                        parents[depth] = false
                    end
                elseif row.currencyID == id then
                    index = i
                    break
                end
            end
            i = i + 1
        end
        local keep = {}
        if index then for _, parent in pairs(parents) do if parent then keep[parent] = true end end end
        for j = #opened, 1, -1 do
            if not keep[opened[j]] then c.ExpandCurrencyList(opened[j], false) end
        end
        index, info = find()
    end
    if not index then return end
    if TokenFramePopup and TokenFramePopup:IsShown() then TokenFramePopup:Hide() end
    frame.selectedToken, frame.selectedID = info.name, nil
    if frame.Update then frame:Update() end
    box:ScrollToElementDataByPredicate(function(data) return not data.isHeader and data.currencyID == id end)
end
