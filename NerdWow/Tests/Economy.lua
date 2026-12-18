local t = ...
local test, equal = t.test, t.equal

test("economia: extensão do esquema 1, histórico diário e dia sem jogar", function()
    local n = t.core()
    local db, root = n.AccountInventory.Open({ schemaVersion = 1,
        chars = { ["Player-1"] = { name = "Exemplo", places = { bags = { tabs = { [1] = "2589" } } } } } })
    local E = n.Economy
    local day = 20834
    local at = day * E.DAY - 1
    equal(next(db.Economy("Player-1")), nil)
    local total,registered,complete=db.GoldSummary()
    equal(total,nil); equal(registered,1); equal(complete,false)
    assert(db.SetEconomy("Player-1", { gold = 10000000000 }, at))
    assert(not db.SetEconomy("Player-1", { gold = 10000000000 }, at))
    assert(db.SetEconomy("Player-1", { gold = 12000000000 }, at + 1))
    assert(db.SetEconomy("Player-1", { gold = 14000000000 }, at + 4))
    assert(db.SetEconomy("Player-1", { gold = 20000000000 }, at + 3 * E.DAY + 1))
    local points, delta = E.History(db.Economy("Player-1"), day + 3)
    equal(#points, 7); equal(points[1].gold, nil); equal(points[3].gold, 10000000000)
    equal(points[4].gold, 14000000000); equal(points[5].gold, 14000000000)
    equal(points[5].observed, false); equal(points[7].observed, true)
    equal(delta, 10000000000)
    local again = n.AccountInventory.Open(root)
    equal(root.schemaVersion, 1); equal(again.Character("Player-1").places.bags.tabs[1], "2589")
    equal(again.Economy("Player-1").gold, 20000000000)
    assert(again.SetWarbandGold(25))
    total,registered,complete=again.GoldSummary()
    equal(total,20000000025); equal(registered,1); equal(complete,true)
    assert(not again.SetEconomy("Player-2", { gold = 10 }, at))
    local future = n.AccountInventory.Open({ schemaVersion = 2, chars = { ["Player-1"] = {} } })
    assert(not future.SetEconomy("Player-1", { gold = 10 }, at))
    assert(again.Forget("Player-1")); equal(next(again.Economy("Player-1")), nil)
end)

test("economia: gravação em lote, renome, limites e RequestTimePlayed silencioso uma vez", function()
    local n = t.core()
    local db = n.AccountInventory.Open()
    local env = setmetatable({}, { __index = _G })
    env._G = env
    local now, tick, money, calls, cooldown = 1800000000, 1, 9000000000, 0, false
    local events, jobs, notified = {}, {}, 0
    local player = { guid = "Player-1", name = "Exemplo", level = 80, realm = "Exemplo", class = "MAGE", faction = "Alliance" }
    env.GetCurrentTitle=function() return 7 end
    env.GetTitleName=function(id) equal(id,7); return "Explorador " end
    env.C_SpecializationInfo={GetSpecialization=function() return 1 end,
        GetSpecializationInfo=function() return 62,"Arcano" end}
    env.GetZoneText=function() return "Dornogal" end
    env.GetMaxLevelForPlayerExpansion=function() return 90 end
    n.AccountInventoryAPI = { Me = function() return player end }
    env.CreateFrame = function()
        return { RegisterEvent = function() end, SetScript = function(_, _, callback) events.dispatch = callback end }
    end
    env.C_Timer = { After = function(delay, fn) jobs[#jobs + 1] = { delay = delay, fn = fn } end }
    local function dispatch(event, ...) events.dispatch(nil, event, ...) end
    local function run(limit)
        local pending = jobs; jobs = {}
        for _, job in ipairs(pending) do
            if job.delay <= limit then job.fn() else jobs[#jobs + 1] = job end
        end
    end
    local registered, lines = true, 0
    env.DEFAULT_CHAT_FRAME = { UnregisterEvent = function() registered = false end,
        RegisterEvent = function() registered = true end }
    env.GetFramesRegisteredForEvent = function() return env.DEFAULT_CHAT_FRAME end
    local function played()
        if registered then lines = lines + 2 end
        dispatch("TIME_PLAYED_MSG", 360000, 600)
    end
    env.RequestTimePlayed = function() calls = calls + 1; played() end
    env.GetServerTime = function() return now end
    env.GetTime = function() return tick end
    env.GetMoney = function() return money end
    env.GetAverageItemLevel = function() return 661, 642.5 end
    env.UnitRace = function() return "Humano" end
    env.UnitClass = function() return "Maga", "MAGE" end
    env.InCombatLockdown = function() return cooldown end
    env.Enum = { BankType = { Account = 2 } }
    env.C_Bank = { FetchDepositedMoney = function(kind) equal(kind, 2); return 45000000000 end }
    local expanded = false
    env.C_CurrencyInfo = {
        GetCurrencyListSize = function() return expanded and 2 or 1 end,
        GetCurrencyListInfo = function(i)
            if i == 1 then return { isHeader = true, isHeaderExpanded = expanded } end
            return { currencyID = 42, name = "Moeda fictícia", quantity = 300, maxQuantity = 500, maxWeeklyQuantity = 100 }
        end,
        ExpandCurrencyList = function(_, value) expanded = value end,
    }
    env.C_Reputation = { GetNumFactions = function() return 2 end, GetFactionDataByIndex = function(i)
        return { factionID = i, name = "Facção fictícia", reaction = 5, currentReactionThreshold = 3000,
            nextReactionThreshold = 9000, currentStanding = 8800 } end }
    env.C_MajorFactions = { GetMajorFactionData = function(id)
        if id == 2 then return { renownLevel = 10, renownReputationEarned = 2200, renownLevelThreshold = 2500 } end
    end }
    t.loadModule("Integration/Diagnostics.lua", n, env)
    t.loadModule("Integration/Economy.lua", n, env)
    local api = n.EconomyAPI
    api.Initialize(db); api.Listen(function() notified = notified + 1 end)
    dispatch("PLAYER_ENTERING_WORLD", true, false); run(.25)
    equal(calls, 1); equal(registered, true); equal(lines, 0); equal(notified, 1)
    equal(expanded, false)
    local snap = db.Economy(player.guid)
    equal(snap.profile.title,"Explorador "); equal(snap.profile.spec,"Arcano"); equal(snap.profile.zone,"Dornogal")
    equal(snap.visited,now); equal(api.Data(false).maxLevel,90)
    equal(snap.gold, money); equal(snap.itemLevel, 642.5); equal(snap.race, "Humano")
    equal(snap.currencies[42].limit, 500); equal(snap.currencies[42].weeklyLimit, 100)
    equal(snap.reputations[1].progress, 5800); equal(snap.reputations[2].level, 10)
    equal((n.Economy.Closest(snap.reputations)).id, 1)
    equal(snap.played.total, 360000); equal(db.WarbandGold(), 45000000000)
    dispatch("PLAYER_ENTERING_WORLD", false, false)
    for _ = 1, 20 do dispatch("PLAYER_MONEY"); dispatch("UPDATE_FACTION") end
    run(.25)
    equal(notified, 1); equal(calls, 1)
    money, now = money + 25, now + 10
    dispatch("PLAYER_MONEY"); run(.25)
    equal(notified, 2); equal(db.Economy(player.guid).gold, money)
    local data=api.Data(false)
    equal(data.loginGold,money-25); equal(data.me.economy.gold-data.loginGold,25)
    equal(data.me.economy.visited,now-10)
    played(); run(.25); equal(lines, 2)
    tick, player.level = 10, 81
    dispatch("PLAYER_LEVEL_UP"); run(.25)
    tick, now = 18, now + 8
    dispatch("PLAYER_LOGOUT")
    equal(db.Economy(player.guid).played.level, 8); equal(db.Character(player.guid).level, 81)
    equal(db.Economy(player.guid).seen, now)
    equal(db.Economy(player.guid).visited,now)
    assert(db.SetCharacter("Player-2",{name="Outro personagem da conta"},now))
    local account=api.Data(true)
    for _,char in ipairs(account.characters) do
        if char.guid=="Player-2" then equal(char.economy.profile,nil) end
    end
    assert(not api.OpenNative("currencies", 42))
    local native, found
    env.ToggleCharacter = function(tab, onlyShow) native = tab; equal(onlyShow, true) end
    env.TokenFrame = { IsVisible = function() return true end, ScrollBox = {
        ScrollToElementDataByPredicate = function(_, predicate) found = predicate({ currencyID = 42 }) end } }
    env.ReputationFrame = { IsVisible = function() return true end }
    assert(api.OpenNative("currencies", 42)); equal(native, "TokenFrame"); equal(found, true)
    equal(env.TokenFrame.selectedToken, "Moeda fictícia")
    assert(api.OpenNative("reputations")); equal(native, "ReputationFrame")
    cooldown = true
    assert(not api.OpenNative("reputations"))
    cooldown = false
    jobs = {}
    api.Initialize(db)
    dispatch("PLAYER_ENTERING_WORLD", false, true); run(.25)
    equal(calls, 1)
    jobs = {}
    env.RequestTimePlayed = function() calls = calls + 1 end
    api.Initialize(db)
    dispatch("PLAYER_ENTERING_WORLD", true, false)
    equal(registered, false)
    run(5)
    equal(registered, true)
    played(); equal(lines, 4)
end)

test("economia: comparação por coluna separa moedas da conta e marca os maiores", function()
    local E = t.core().Economy
    local chars = {
        { economy = { gold = 0, currencies = { [1] = { name = "A", quantity = 4 }, [2] = { name = "B", quantity = 9, shared = true } } } },
        { economy = { gold = 100, currencies = { [1] = { name = "A", quantity = 8 } } } },
        { economy = {} },
    }
    local columns = E.Columns(chars, "currencies")
    equal(#columns, 1); equal(columns[1].best, 8)
    equal(E.Columns(chars, "gold")[1].best, 100)
    equal(E.Score("reputations", { level = 4, progress = 25, limit = 100 }), 4.25)
end)

local function scene(width, height)
    local s = t.configuration.accountFixtureScene(width, height)
    local env = s.r.env
    env.next=next
    t.loadModule("Integration/Economy.lua", s.n, env)
    t.loadModule("Integration/EconomyWindow.lua", s.n, env)
    local UI = s.n.EconomyUI
    UI.Initialize(s.settings, { Pieces = function() return s.profiles.Pieces() end })
    UI.UseFixture(s.n.SelfTestFixtures.Economy())
    return s, UI
end
t.configuration.economyScene = scene

test("economia: cabeçalho de Ouro alterna a ordem dos saldos",function()
    local s,UI=scene(3440,1440)
    assert(UI.Toggle(true))
    UI.SetTab(2)
    local function rowY(name)
        for _,frame in ipairs(s.r.frames) do
            if frame:IsShown() and frame.description and frame.description:sub(1,#name+3)==name.." ·" then
                local _,_,_,_,y=frame:GetPoint()
                return y
            end
        end
    end
    assert(rowY("Thalyss")>rowY("Brontus"))
    for _,frame in ipairs(s.r.frames) do
        if frame:IsShown() and frame.description=="Ouro · maior primeiro" then
            frame.scripts.OnClick(frame)
            break
        end
    end
    assert(rowY("Thalyss")<rowY("Brontus"))
end)

test("economia: geometria nas duas resoluções, escala grande e abas por teclado", function()
    for _, size in ipairs({ {1280, 720}, {2560, 1440} }) do
        local s, UI = scene(size[1], size[2])
        s.settings.Set("textSize", 130)
        assert(UI.Toggle(true))
        local surface = UI.Surface()
        assert(surface.geometry and surface.geometry.capacity >= 2)
        local pos = surface.frame.points[1]
        local scale = surface.root:GetScale()
        assert(pos[4] >= 0 and (pos[4] + surface.frame:GetWidth()) * scale <= size[1] + .5)
        assert(pos[5] <= 0 and (-pos[5] + surface.frame:GetHeight()) * scale <= size[2] + .5)
        UI.Key(surface.root, "RIGHT")
        equal(UI.Surface().tab, 2)
        UI.SetMode(2); equal(UI.Surface().mode, 2)
        UI.SetMode(3); equal(UI.Surface().mode, 3)
        UI.Key(surface.root, "ESCAPE")
        assert(not surface.root:IsShown())
    end
end)

-- 0.46.0: com a janela escondida pelo isolamento dos prints, o autoteste trocava o modo e UI.SetMode chamava o render
-- sem leiaute ("EconomyWindow.lua:434: attempt to index local 'g'"). Fechada ou sem leiaute, nada é desenhado.
test("economia: modo, coluna, rolagem e teclado sem leiaute ou com a janela fechada não falham",function()
    local s, UI = scene(1280, 720)
    local faults = {}
    s.n.DiagnosticAPI.Bind(function(entry) faults[#faults + 1] = entry.code end)
    UI.SetTab(2); UI.SetMode(2); UI.Column(1); UI.Scroll(3); UI.Refresh()
    assert(UI.Toggle(true)); UI.SetTab(2); UI.SetMode(2)
    local surface = UI.Surface()
    assert(surface.geometry and surface.tab == 2 and surface.mode == 2)
    UI.Toggle(false); UI.SetMode(3); UI.Column(1); UI.Scroll(1); UI.Refresh()
    UI.Key(surface.root, "RIGHT")
    equal(#faults, 0, table.concat(faults, ", "))
    assert(UI.Toggle(true)); equal(UI.Surface().mode, 3)
end)
