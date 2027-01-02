-- Executado pelo harness; não é carregado pelo TOC nem depende de APIs reais.
local sources, toc, previewFonts = ...
assert(_VERSION == "Lua 5.1", "Os testes exigem runtime compatível com Lua 5.1")
local passed = 0
local only = select(4,...)
if only == "" then only = nil end
local function test(name, callback)
    if only and not name:find(only, 1, true) then return end
    nwProgress("Lua | em andamento: "..name)
    local ok, failure = xpcall(callback,debug.traceback)
    nwProgress((ok and "APROVADO " or "REPROVADO ")..name)
    if not ok and _G.NERDWOW_FAILURES then table.insert(_G.NERDWOW_FAILURES, name .. ": " .. tostring(failure):sub(1, 600)); return end
    assert(ok, name .. ": " .. tostring(failure))
    passed = passed + 1
end
-- Percentil p (0..1) de uma lista de números (cópia ordenada; nil com a lista vazia). Critério de tempo robusto à carga
-- da máquina (Medição-de-desempenho.md, "Critério de pico").
local function percentile(list, p)
    if #list == 0 then return nil end
    local sorted = {}
    for i, v in ipairs(list) do sorted[i] = v end
    table.sort(sorted)
    return sorted[math.max(1, math.min(#sorted, math.ceil(#sorted * p)))]
end
local function equal(actual, expected)
    assert(actual == expected, "esperado " .. tostring(expected) .. ", obtido " .. tostring(actual))
end
local function loadModule(path, namespace, environment)
    if path:match("^Integration/") and not namespace.Performance and path~="Integration/Performance.lua" then
        loadModule("Integration/Performance.lua",namespace,_G)
    end
    local chunk = assert(loadstring(assert(sources[path], path), "@" .. path))
    setfenv(chunk, environment)
    chunk("NerdWow", namespace)
end
local function core()
    local namespace = {}
    local environment = setmetatable({ type = type, math = math, string = string,
        pairs = pairs, ipairs = ipairs, table = table, tonumber = tonumber, tostring = tostring, pcall = pcall, error = error }, {
        __index = function(_, key) error("Global proibida no núcleo: " .. key) end,
    })
    loadModule("Interface/ItemQuality.lua", namespace, environment)
    loadModule("Interface/Dwell.lua", namespace, environment)
    loadModule("Interface/Pieces.lua", namespace, environment)
    loadModule("Interface/Corners.lua", namespace, environment)
    loadModule("Interface/ChatSystem.lua", namespace, environment)
    loadModule("Interface/Chat.lua", namespace, environment)
    loadModule("Interface/Notifications.lua", namespace, environment)
    loadModule("Interface/MinimapFrame.lua", namespace, environment)
    loadModule("Dialogue/Quest.lua", namespace, environment)
    loadModule("Dialogue/QuestSession.lua", namespace, environment)
    loadModule("Dialogue/Gossip.lua", namespace, environment)
    loadModule("Dialogue/GossipSession.lua", namespace, environment)
    loadModule("Commerce/Merchant.lua", namespace, environment)
    loadModule("Commerce/MerchantSession.lua", namespace, environment)
    loadModule("Inventory/Bag.lua", namespace, environment)
    loadModule("Inventory/Account.lua", namespace, environment)
    loadModule("Inventory/NewItemsSeen.lua", namespace, environment)
    loadModule("Inventory/Professions.lua", namespace, environment)
    loadModule("Inventory/Economy.lua", namespace, environment)
    loadModule("Inventory/ItemSearch.lua", namespace, environment)
    loadModule("Inventory/BagsModel.lua", namespace, environment)
    loadModule("Inventory/BankOrganizer.lua", namespace, environment)
    loadModule("Interface/Themes.lua", namespace, environment)
    loadModule("Interface/Typography.lua", namespace, environment)
    loadModule("Interface/StatusBars.lua", namespace, environment)
    loadModule("Interface/WindowLayout.lua", namespace, environment)
    loadModule("Interface/BookArt.lua", namespace, environment)
    loadModule("Interface/Cinematic.lua", namespace, environment)
    loadModule("Interface/Conversation.lua", namespace, environment)
    loadModule("Interface/QuestPresentation.lua", namespace, environment)
    loadModule("Interface/MerchantPresentation.lua", namespace, environment)
    loadModule("Interface/ConversationController.lua", namespace, environment)
    loadModule("Journal/Schema.lua", namespace, environment)
    loadModule("Journal/Journal.lua", namespace, environment)
    loadModule("Diagnostics/Diagnostics.lua", namespace, environment)
    loadModule("Diagnostics/Layout.lua", namespace, environment)
    loadModule("Diagnostics/SelfTest.lua", namespace, environment)
    loadModule("Diagnostics/Sentinel.lua", namespace, environment)
    loadModule("Diagnostics/SelfTestFixtures.lua", namespace, environment)
    loadModule("Configuration/Settings.lua", namespace, environment)
    loadModule("Configuration/OrganizerSettings.lua", namespace, environment)
    loadModule("Configuration/Profiles.lua", namespace, environment)
    loadModule("Minimap/Button.lua", namespace, environment)
    for _,path in ipairs({"Configuration/Registry.lua","Configuration/GeneralOptions.lua","Configuration/ChatOptions.lua","Interface/ConversationOptions.lua","Interface/CinematicOptions.lua",
        "Configuration/BagOptions.lua","Configuration/InventoryOptions.lua","Configuration/CornerOptions.lua","Configuration/NotificationOptions.lua","Configuration/MinimapOptions.lua","Configuration/PlannedOptions.lua","Configuration/ProfileOptions.lua","Journal/Options.lua","Diagnostics/Options.lua","Configuration/AboutOptions.lua",
        "Configuration/Catalog.lua","Configuration/Book.lua"}) do loadModule(path,namespace,environment) end
    return namespace
end
local A, B = "Player-1234-ABCDEF01", "Player-5678-ABCDEF02"
local TIME = 1795000000
local function context(key)
    return { guid = key or A, name = "Exemplo", realm = "Reino",
        raceID = 1, race = "Human", raceName = "Humano", classID = 8,
        class = "MAGE", className = "Mago", level = 80, faction = "Alliance" }
end
local function location(mapID, zone, subZone)
    return { mapID = mapID, zone = zone or "Ventobravo", subZone = subZone or "" }
end
local function serialize(value)
    if type(value) == "string" then return string.format("%q", value) end
    if type(value) ~= "table" then return tostring(value) end
    local fields = {}
    for key, field in pairs(value) do
        fields[#fields + 1] = "[" .. serialize(key) .. "]=" .. serialize(field)
    end
    table.sort(fields)
    return "{" .. table.concat(fields, ",") .. "}"
end
local function roundtrip(value)
    return assert(loadstring("return " .. serialize(value)))()
end
local function event(sequence, kind, key, payload)
    return { id = (key or A) .. ":" .. string.format("%.0f", sequence), sequence = sequence,
        timestamp = TIME, type = kind or "CHARACTER_CONTEXT", characterKey = key or A,
        payload = payload or context(key) }
end
local function rootWith(count)
    local root = { schemaVersion = 1, nextSequence = count + 1, droppedEvents = 0, events = {} }
    for index = 1, count do root.events[index] = event(index) end
    return root
end
local function rejectedUnchanged(namespace, value, expected)
    local before = serialize(value)
    local handle, returned, code = namespace.Journal.Open(value)
    equal(handle, nil)
    equal(returned, value)
    equal(code, expected)
    equal(serialize(value), before)
end

test("primeira abertura e núcleo sem globals do WoW", function()
    local n = core()
    local journal, root = n.Journal.Open(nil)
    equal(root.schemaVersion, 1)
    equal(root.nextSequence, 1)
    equal(root.droppedEvents, 0)
    equal(journal.GetStatus().totalEvents, 0)
    assert(n.Schema.ValidateRoot(root))
end)

test("diário respeita bytes antes do limite de itens", function()
    local n=core()
    local journal,root=n.Journal.Open(nil)
    assert(journal.Append("CHARACTER_CONTEXT", A, TIME, context()))
    n.Schema.BUDGET.Journal=n.Schema.Bytes(root.events[1])+170
    assert(journal.Append("CHARACTER_CONTEXT", A, TIME+1, context()))
    equal(#root.events,1)
    equal(root.events[1].sequence,2)
    equal(root.droppedEvents,1)
end)

test("envelope e fotografia do contexto", function()
    local n = core()
    local journal, root = n.Journal.Open(nil)
    local payload = context()
    payload.extra = { ignored = true }
    equal(journal.Append("CHARACTER_CONTEXT", A, TIME, payload), A .. ":1")
    payload.name = "Alterado"
    equal(root.events[1].payload.name, "Exemplo")
    equal(root.events[1].payload.extra, nil)
    equal(root.events[1].timestamp, TIME)
    local status = journal.GetStatus()
    status.totalEvents = 999
    equal(journal.GetStatus().totalEvents, 1)
end)

test("IDs persistem após serialização e relógio regressivo", function()
    local n = core()
    local journal, root = n.Journal.Open(nil)
    local first = journal.Append("CHARACTER_CONTEXT", A, TIME, context())
    equal(journal.Append("CHARACTER_CONTEXT", A, TIME, context()), A .. ":2")
    local reloaded = roundtrip(root)
    local resumed = assert(core().Journal.Open(reloaded))
    equal(resumed.Append("CHARACTER_CONTEXT", B, TIME - 50, context(B)), B .. ":3")
    equal(reloaded.events[1].id, first)
    equal(resumed.GetStatus().lastTimestamp, TIME - 50)
end)

test("local igual ignora contextos e outros personagens entre sessões", function()
    local n = core()
    local journal, root = n.Journal.Open(nil)
    assert(journal.Append("LOCATION_CHANGED", A, TIME, location(84)))
    assert(journal.Append("CHARACTER_CONTEXT", A, TIME, context()))
    assert(journal.Append("LOCATION_CHANGED", B, TIME, location(85)))
    local resumed = assert(n.Journal.Open(roundtrip(root)))
    local id, code = resumed.Append("LOCATION_CHANGED", A, TIME + 1, location(84))
    equal(id, nil)
    equal(code, "duplicate_location")
    equal(resumed.GetStatus().totalEvents, 3)
    equal(resumed.Append("LOCATION_CHANGED", A, TIME, location(85)), A .. ":4")
    equal(resumed.Append("LOCATION_CHANGED", A, TIME, location(84)), A .. ":5")
end)

test("igualdade de mapa, zona e subzona; mapa ausente é permitido", function()
    local journal = assert(core().Journal.Open(nil))
    assert(journal.Append("LOCATION_CHANGED", A, TIME, location(nil)))
    local _, code = journal.Append("LOCATION_CHANGED", A, TIME, location(nil))
    equal(code, "duplicate_location")
    assert(journal.Append("LOCATION_CHANGED", A, TIME, location(84)))
    assert(journal.Append("LOCATION_CHANGED", A, TIME, location(84, "Outra")))
    assert(journal.Append("LOCATION_CHANGED", A, TIME, location(84, "Outra", "Interior")))
    equal(journal.GetStatus().totalEvents, 4)
end)

test("entradas inválidas não consomem sequência nem alteram a raiz", function()
    local journal, root = core().Journal.Open(nil)
    local invalid = { { "LOCATION_CHANGED", A, TIME, location(0) },
        { "LOCATION_CHANGED", A, TIME, { zone = "", subZone = "" } },
        { "LOCATION_CHANGED", A, TIME, { zone = "Zona" } },
        { "CHARACTER_CONTEXT", B, TIME, context(A) },
        { "CHARACTER_CONTEXT", "nome-reino", TIME, context() },
        { "CHARACTER_CONTEXT", A, 0, context() },
        { "CHARACTER_CONTEXT", A, 0 / 0, context() },
        { "CHARACTER_CONTEXT", A, math.huge, context() },
        { "CHARACTER_CONTEXT", A, TIME + 0.5, context() } }
    local before = serialize(root)
    for _, input in ipairs(invalid) do
        local id, code = journal.Append(unpack(input))
        equal(id, nil)
        equal(code, "invalid_input")
        equal(serialize(root), before)
    end
    local _, code = journal.Append("QUEST_ABANDONED", A, TIME, {})
    equal(code, "unsupported_type")
end)

test("contexto obrigatório e facção neutra", function()
    local journal = assert(core().Journal.Open(nil))
    for _, field in ipairs({ "guid", "name", "realm", "raceID", "race", "raceName",
        "classID", "class", "className", "level", "faction" }) do
        local payload = context()
        payload[field] = nil
        local _, code = journal.Append("CHARACTER_CONTEXT", A, TIME, payload)
        equal(code, "invalid_input")
    end
    local payload = context()
    payload.faction = "Neutral"
    assert(journal.Append("CHARACTER_CONTEXT", A, TIME, payload))
end)

test("raiz inválida e esquema futuro preservados", function()
    local n = core()
    rejectedUnchanged(n, false, "invalid_root")
    rejectedUnchanged(n, "danificado", "invalid_root")
    rejectedUnchanged(n, {}, "unsupported_schema")
    local root = rootWith(1)
    root.schemaVersion = 2
    root.future = "preservar"
    rejectedUnchanged(n, root, "unsupported_schema")
end)

test("campos obrigatórios da raiz não são reconstruídos silenciosamente", function()
    local n = core()
    for field, code in pairs({ nextSequence = "invalid_sequence", droppedEvents = "invalid_sequence",
        events = "invalid_events" }) do
        local root = rootWith(1)
        root[field] = nil
        rejectedUnchanged(n, root, code)
    end
end)

test("arrays esparsos e chaves indevidas são preservados e bloqueados", function()
    local n = core()
    local root = rootWith(3)
    root.events[2] = nil
    rejectedUnchanged(n, root, "invalid_events")
    for _, key in ipairs({ 0, -1, 1.5, "metadata" }) do
        root = rootWith(1)
        root.events[key] = event(1)
        rejectedUnchanged(n, root, "invalid_events")
    end
end)

test("corrupção parcial preserva inclusive eventos válidos", function()
    local n = core()
    for _, field in ipairs({ "id", "sequence", "timestamp", "type", "characterKey", "payload" }) do
        local root = rootWith(2)
        root.events[2][field] = false
        rejectedUnchanged(n, root, "invalid_event")
    end
    local root = rootWith(2)
    root.events[2].payload.realm = ""
    rejectedUnchanged(n, root, "invalid_event")
end)

test("contadores inconsistentes e sequências fora de ordem", function()
    local n = core()
    for _, counter in ipairs({ 1, 2, -1, 3.5, math.huge }) do
        local root = rootWith(2)
        root.nextSequence = counter
        rejectedUnchanged(n, root, "invalid_sequence")
    end
    local root = rootWith(2)
    root.events[2] = event(1)
    rejectedUnchanged(n, root, "invalid_sequence")
    root = rootWith(2)
    root.events[1], root.events[2] = root.events[2], root.events[1]
    rejectedUnchanged(n, root, "invalid_sequence")
end)

test("campos e tipos aditivos preservados sem novas escritas desconhecidas", function()
    local n = core()
    local root = rootWith(2)
    root.extension = { preserved = true }
    root.events[1].extra = "preservar"
    root.events[2].type = "FUTURE_EVENT"
    root.events[2].payload = { extra = { value = 1 } }
    local before = serialize(root)
    local journal = assert(n.Journal.Open(root))
    equal(serialize(root), before)
    equal(journal.GetStatus().lastType, "FUTURE_EVENT")
    local _, code = journal.Append("FUTURE_EVENT", A, TIME, {})
    equal(code, "unsupported_type")
end)

test("retenção descarta os mais antigos e preserva IDs e contador", function()
    local n = core()
    local journal, root = n.Journal.Open(nil)
    for index = 1, n.Schema.MAX_EVENTS + 7 do
        assert(journal.Append("CHARACTER_CONTEXT", A, TIME, context()))
    end
    equal(#root.events, 5000)
    equal(root.events[1].id, A .. ":8")
    equal(root.events[5000].id, A .. ":5007")
    equal(root.nextSequence, 5008)
    equal(root.droppedEvents, 7)
    assert(n.Schema.ValidateRoot(root))
    local resumed = assert(n.Journal.Open(roundtrip(root)))
    equal(resumed.Append("CHARACTER_CONTEXT", A, TIME, context()), A .. ":5008")
end)

test("retenção só ocorre depois da validação completa", function()
    local n = core()
    local root = rootWith(n.Schema.MAX_EVENTS + 2)
    root.events[#root.events].payload.name = ""
    rejectedUnchanged(n, root, "invalid_event")
    root.events[#root.events].payload.name = "Exemplo"
    assert(n.Journal.Open(root))
    equal(#root.events, 5000)
    equal(root.events[1].sequence, 3)
    equal(root.droppedEvents, 2)
end)

test("histórico descartado permite nova base de local", function()
    local n = core()
    local root = rootWith(n.Schema.MAX_EVENTS)
    root.events[1] = event(1, "LOCATION_CHANGED", A, location(84))
    local journal = assert(n.Journal.Open(root))
    assert(journal.Append("CHARACTER_CONTEXT", B, TIME, context(B)))
    assert(journal.Append("LOCATION_CHANGED", A, TIME, location(84)))
end)

test("limite numérico, formato decimal e saturação de descartes", function()
    local n = core()
    local root = rootWith(0)
    root.nextSequence = n.Schema.MAX_SEQUENCE - 1
    local journal = assert(n.Journal.Open(root))
    equal(journal.Append("CHARACTER_CONTEXT", A, TIME, context()), A .. ":9007199254740990")
    local before = serialize(root)
    local _, code = journal.Append("CHARACTER_CONTEXT", A, TIME, context())
    equal(code, "sequence_exhausted")
    equal(serialize(root), before)
    assert(n.Schema.ValidateRoot(root))
    root = rootWith(n.Schema.MAX_EVENTS + 1)
    root.droppedEvents = n.Schema.MAX_SEQUENCE
    assert(n.Journal.Open(root))
    equal(root.droppedEvents, n.Schema.MAX_SEQUENCE)
end)

-- As integrações carregam os arquivos na ordem real do TOC em um ambiente isolado.
local metadata, order = {}, {}
for line in toc:gmatch("[^\r\n]+") do
    local key, value = line:match("^##%s*([^:]+):%s*(.+)$")
    if key then metadata[key] = value
    elseif line:match("%.lua$") then order[#order + 1] = line:gsub("\\", "/") end
end
local function client(saved, settings, absentSettings)
    local state = { guid = A, mapID = 84, zone = "Ventobravo", subZone = "",
        time = TIME, messages = {}, registered = {}, secret = {},
        inCombat = false, reloads = 0, popupRequests = 0,
        cursorX = 400, cursorY = 300, scale = 1, shape = "ROUND", tooltipLines = {} }
    state.quest = { id = 101, title = "Os nomes nas margens", description = "Recupere a história.",
        objectiveText = "Traga três tomos.", progressText = "Encontrou os tomos?", rewardText = "Eles serão lembrados.",
        objectives = { { text = "Tomos", type = "item", numFulfilled = 1, numRequired = 3, finished = false } },
        choices = { { itemID = 501, name = "Pena", icon = 1234, quantity = 1, quality = 3 },
            { itemID = 502, name = "Tinteiro", icon = 1235, quantity = 2, quality = 4 } },
        fixed = { { itemID = 503, name = "Tomo", icon = 1236, quantity = 1, quality = 2 } },
        required = { { itemID = 504, name = "Tomos chamuscados", icon = 1237, quantity = 3, quality = 1 } },
        money = 120, experience = 450 }
    state.npc = { guid = "Creature-0-123-0-84-777-ABC", name = "Arquivista", faction = "Alliance",
        subtitle = "<Guardiã dos registros>" }
    state.gossip = { text = "Bem-vindo ao arquivo.",
        options = { { gossipOptionID = 7001, orderIndex = 0, name = "Conte-me sua história.", icon = 134400, status = 0, flags = 0 } },
        available = { { questID = 101, title = "Os nomes nas margens", isImportant = true, questInfoID = 0 } },
        active = { { questID = 202, title = "Um registro antigo", isComplete = false, isTrivial = true } } }
    state.timers = {}
    if settings == nil and not absentSettings then
        settings = { schemaVersion = 1, minimapHidden = false, minimapAngle = 225 , dialogEnabled = true}
    end
    local env = {
        rawget=rawget,
        NerdWow_Journal = saved, NerdWow_Settings = settings, type = type, pairs = pairs, ipairs = ipairs,
        math = math, string = string, pcall = pcall, tonumber = tonumber,
        table = table, error = error, assert = assert, tostring = tostring,
        xpcall = xpcall, unpack = unpack, select = select, setmetatable = setmetatable,
        debugstack = function() return debug.traceback("stack",2) end,
        time = function() return TIME end,
        SlashCmdList = {}, date = os.date, StaticPopupDialogs = {},
        UIParent = false, GameFontNormal = {},Enum={TooltipDataLineType={None=0,UnitName=2,UnitLevel=47,UnitType=48}},C_QuestInfoSystem=false,
        UnitTokenFromGUID=false,C_Item=false,Settings=false,C_Container=false,
        NUM_TOTAL_EQUIPPED_BAG_SLOTS=false,NUM_BAG_SLOTS=false,
    }
    env._G=env
    env.InCombatLockdown = function() return state.inCombat end
    env.C_UI = { Reload = function() state.reloads = state.reloads + 1 end }
    env.StaticPopup_Show = function(which)
        assert(env.StaticPopupDialogs[which], "Confirmação não registrada")
        state.popupRequests = state.popupRequests + 1
        if state.popupUnavailable then return nil end
        state.popup = { which = which }
        return state.popup
    end
    env.issecretvalue = function(value) return value == state.secret end
    env.UnitName = function(unit)
        if unit == "npc" then return state.npc and state.npc.name end
        equal(unit, "player"); return "Exemplo", nil
    end
    env.GetRealmName = function() return "Reino" end
    env.UnitRace = function() return "Humano", "Human", 1 end
    env.UnitClass = function() return "Mago", "MAGE", 8 end
    env.UnitGUID = function(unit)
        if unit == "npc" then return state.npc and state.npc.guid end
        return state.guid
    end
    env.UnitLevel = function() return 80 end
    env.UnitFactionGroup = function(unit)
        if unit == "npc" then return state.npc and state.npc.faction end
        return "Alliance"
    end
    env.UnitExists = function(unit) equal(unit, "npc"); return state.npc ~= nil end
    env.C_TooltipInfo = { GetUnit = function(unit)
        equal(unit, "npc")
        if state.unitTooltip then return state.unitTooltip end
        local lines={{leftText=state.npc and state.npc.name,type=2}}
        if state.npc and state.npc.subtitle~=nil then
            lines[#lines+1]={leftText=state.npc.subtitle,type=state.subtitleType or 0}
        end
        lines[#lines+1]={leftText="Nível 30",type=0}
        return {lines=lines}
    end }
    env.TOOLTIP_UNIT_LEVEL="Nível %s"
    env.GetQuestID = function() return state.quest.id end
    env.QuestGetAutoAccept=function() return state.autoAccept==true end
    env.IsQuestCompletable=function() return state.completable==true end
    env.QuestFlagsPVP=function() return state.pvpQuest==true end
    env.GetQuestMoneyToGet=function() return state.questCost or 0 end
    for _, entry in ipairs({ { "GetTitleText", "title" }, { "GetQuestText", "description" },
        { "GetObjectiveText", "objectiveText" }, { "GetProgressText", "progressText" },
        { "GetRewardText", "rewardText" }, { "GetRewardMoney", "money" }, { "GetRewardXP", "experience" } }) do
        local field = entry[2]
        env[entry[1]] = function() return state.quest[field] end
    end
    env.C_QuestLog = {
        GetQuestObjectives = function(id) if id == state.quest.id then return state.quest.objectives end end,
        GetTitleForQuestID = function(id) return state.logTitle or (id == state.quest.id and state.quest.title or nil) end,
    }
    env.C_QuestOffer = { GetHideRequiredItems = function() return state.hideRequired end }
    local function questItems(kind)
        return state.quest[kind == "reward" and "fixed" or kind == "choice" and "choices" or "required"]
    end
    env.GetNumQuestItems = function() return state.quest.required and #state.quest.required end
    env.GetNumQuestChoices = function() return state.quest.choices and #state.quest.choices end
    env.GetNumQuestRewards = function() return state.quest.fixed and #state.quest.fixed end
    env.IsQuestItemHidden = function(index) return state.hiddenItem == index end
    env.GetQuestItemInfo = function(kind, index)
        local item = questItems(kind)[index]
        return item.name, item.icon, item.quantity, item.quality, true, item.itemID
    end
    env.GetQuestItemLink = function(kind, index) return questItems(kind)[index].link end
    env.hooksecurefunc = function(object, name, callback)
        if type(object) == "string" then
            if object == "GetQuestReward" then state.rewardHook = name; return end
            -- Ganchos pós-chamada globais do comércio e do aviso de câmera.
            local original = rawget(env, object)
            assert(type(original) == "function", "gancho sem função: " .. object)
            state.hooks = state.hooks or {}; state.hooks[object] = (state.hooks[object] or 0) + 1
            env[object] = function(...) original(...); name(...) end
            return
        end
        local original = object[name]
        object[name] = function(...) original(...); callback(...) end
    end
    env.GetQuestReward = function(index)
        if state.rewardHook then state.rewardHook(index) end
    end
    -- 0.57.0: NewTicker guarda o repetidor (state.tickers); state.tick() dispara os ativos uma vez.
    state.tickers = {}
    env.C_Timer = { After = function(delay, callback)
        assert(delay==0 or delay==.1 or delay==1 or delay==2)
        if delay==2 then return end
        state.timers[#state.timers + 1] = callback
    end, NewTicker = function(seconds, callback)
        local ticker = { seconds = seconds, callback = callback }
        function ticker:Cancel() self.cancelled = true end
        state.tickers[#state.tickers + 1] = ticker
        return ticker
    end }
    state.tick = function()
        for _, ticker in ipairs(state.tickers) do if not ticker.cancelled then ticker.callback(ticker) end end
    end
    env.C_GossipInfo = {
        GetText = function() return state.gossip.text end,
        GetOptions = function() return state.gossip.options end,
        GetAvailableQuests = function() return state.gossip.available end,
        GetActiveQuests = function() return state.gossip.active end,
        SelectOption = function(...) if state.selectionEffect then state.selectionEffect(...) end end,
        SelectOptionByIndex = function(...) if state.selectionEffect then state.selectionEffect(...) end end,
    }
    env.GetGreetingText = function() return state.gossip.text end
    env.GetNumAvailableQuests = function() return #state.gossip.available end
    env.GetAvailableTitle = function(index) return state.gossip.available[index].title end
    env.GetAvailableQuestInfo = function(index)
        local q = state.gossip.available[index]
        return q.isTrivial, q.frequency, q.repeatable, q.isLegendary, q.questID, q.isImportant, q.isMeta, q.questInfoID
    end
    env.GetNumActiveQuests = function() return #state.gossip.active end
    env.GetActiveTitle = function(index)
        local q = state.gossip.active[index]; return q.title, q.isComplete
    end
    env.GetActiveQuestID = function(index) return state.gossip.active[index].questID end
    env.IsActiveQuestTrivial = function(index) return state.gossip.active[index].isTrivial end
    env.GetServerTime = function() return state.time end
    env.C_Map = { GetBestMapForUnit = function(unit)
        equal(unit, "player")
        return state.mapID
    end }
    env.GetZoneText = function() return state.zone end
    env.GetSubZoneText = function() return state.subZone end
    env.GetCursorPosition = function() return state.cursorX, state.cursorY end
    env.GetMinimapShape = function() return state.shape end
    env.Minimap = {
        GetFrameLevel = function() return 5 end,
        GetCenter = function() return 400, 300 end,
        GetWidth = function() return state.width or 198 end,
        GetHeight = function() return state.height or 198 end,
        GetEffectiveScale = function() return state.scale end,
        HookScript = function(_, name, callback)
            equal(name, "OnSizeChanged"); state.resize = callback
        end,
    }
    env.GameTooltip = {
        SetOwner = function(_, owner, anchor) state.tooltipOwner = owner; equal(anchor, "ANCHOR_LEFT") end,
        IsOwned = function(_, owner) return state.tooltipOwner == owner end,
        Hide = function() state.tooltipOwner = nil; state.tooltipVisible = false end,
        SetText = function(_, text) state.tooltipLines = { text } end,
        AddLine = function(_, text) state.tooltipLines[#state.tooltipLines + 1] = text end,
        Show = function() state.tooltipVisible = true end,
    }
    -- Como no cliente 12.1.7: arquivo solto de addon não está no índice CASC; GetFileIDFromPath devolve nil antes
    -- do primeiro uso e um ID local negativo depois. state.loadingTextures recusa o arquivo só enquanto a tela de
    -- carregamento não termina (PLAYER_ENTERING_WORLD a limpa).
    state.localFiles, state.loadingOrder = {}, {}
    local function addonPath(path)
        return type(path) == "string" and path:gsub("/", "\\"):lower():find("^interface\\addons\\") ~= nil
    end
    env.GetFileIDFromPath = function(path)
        if state.missingTextures and state.missingTextures[path] then return nil end
        if addonPath(path) then return state.localFiles[path] end
        return 100000
    end
    env.IsInInstance = function()
        if state.instance then return true, state.instance end
        return false, "none"
    end
    local function texture()
        local t = {}
        function t:SetTexture(path)
            self.path = path
            if state.loadingTextures and path and state.loadingTextures[path] then return false end
            if state.missingTextures and path and state.missingTextures[path] then return false end
            if addonPath(path) and not state.localFiles[path] then state.localFiles[path] = -1 - #state.loadingOrder; state.loadingOrder[#state.loadingOrder + 1] = path end
            return true
        end
        function t:SetSize(width, height) self.width, self.height = width, height end
        function t:SetPoint(...) self.point = { ... } end
        function t:SetAllPoints(target) self.allPoints = target end
        function t:ClearAllPoints() self.point = nil end
        function t:SetColorTexture(...) self.color = { ... } end
        function t:AddMaskTexture(mask) self.mask = mask end
        function t:SetTexCoord(...) self.texCoord = { ... } end
        function t:SetVertexColor(...) self.vertexColor = { ... } end
        return t
    end
    env.C_AddOns = { GetAddOnMetadata = function(name, key)
        equal(name, "NerdWow"); return metadata[key]
    end }
    env.print = function(message)
        state.messages[#state.messages + 1] = message
    end
    env.CreateFrame = function(frameType, name, parent)
        if name=="NerdWowChatEvents" then
            local listener={events={}}
            function listener:RegisterEvent(event) self.events[event]=true end
            function listener:SetScript(event,callback)
                equal(event,"OnEvent")
                self.callback=callback
            end
            state.chatEvents=listener
            return listener
        end
        if frameType=="Frame" and parent==env.UIParent then
            local frame={shown=true}
            function frame:Hide() self.shown=false end
            -- 0.58.0: fundo opaco do print do autoteste (SelfTest.lua).
            function frame:Show() self.shown=true end
            function frame:IsShown() return self.shown end
            function frame:SetFrameStrata(value) self.strata=value end
            function frame:SetFrameLevel(value) self.level=value end
            function frame:SetAllPoints(target) self.allPoints=target end
            function frame:CreateTexture(_,layer) local t=texture(); t.layer=layer; self.textures=self.textures or {}; self.textures[#self.textures+1]=t; return t end
            function frame:SetSize() end
            function frame:SetPoint() end
            function frame:SetAlpha(value) self.alpha=value end
            function frame:EnableMouse(value) self.mouse=value end
            function frame:CreateFontString(_,layer,template)
                equal(layer,"OVERLAY"); equal(template,"GameFontNormal")
                local font={font="Fonts\\FRIZQT__.TTF",parent=self}
                function font:SetFont(path,size,flags)
                    assert(type(path)=="string" and type(size)=="number" and size>0)
                    assert(flags==nil or flags=="" or flags=="OUTLINE")
                    state.fontCalls=state.fontCalls or {}
                    state.fontCalls[#state.fontCalls+1]={path=path,size=size,flags=flags}
                    if state.rejectFont and state.rejectFont(path,size,flags) then return false end
                    if state.deferFont and path:find("NerdWow\\Fonts\\",1,true) then
                        local token=(self.request or 0)+1; self.request=token
                        state.timers[#state.timers+1]=function()
                            if self.request==token then self.font,self.size,self.flags=path,size,flags end
                        end
                        return false
                    end
                    self.font,self.size,self.flags=path,size,flags
                    return true
                end
                function font:GetFont() return self.font,self.size or 12,self.flags or "" end
                function font:SetFontObject()
                    self.request=(self.request or 0)+1; self.font,self.size,self.flags="Fonts\\FRIZQT__.TTF",12,""
                end
                function font:SetPoint() end
                function font:SetSize() end
                function font:SetWordWrap() end
                function font:SetNonSpaceWrap() end
                function font:SetText(text) self.text=text end
                function font:GetUnboundedStringWidth() return #(self.text or "")*(self.size or 12)*.45 end
                function font:GetStringHeight() return (self.size or 12)*1.4 end
                frame.label=font
                return font
            end
            state.fontFrames=state.fontFrames or {}
            state.fontFrames[#state.fontFrames+1]=frame
            return frame
        end
        if frameType == "Button" then
            equal(name, nil); equal(parent, env.Minimap)
            local button = { scripts = {}, textures = {}, shown = true }
            function button:SetSize(width, height) self.width, self.height = width, height end
            function button:SetFrameLevel(level) self.level = level end
            function button:RegisterForClicks(value) equal(value, "LeftButtonUp") end
            function button:SetHitRectInsets(...) self.insets = { ... } end
            function button:CreateMaskTexture() self.mask = texture(); return self.mask end
            function button:CreateTexture(_, layer)
                local t = texture(); t.layer = layer; self.textures[#self.textures + 1] = t; return t
            end
            function button:SetHighlightTexture(path, mode)
                self.highlight = texture(); self.highlight.path = path; self.highlight.mode = mode
            end
            function button:GetHighlightTexture() return self.highlight end
            function button:SetPushedTexture(path) self.pushed = texture(); self.pushed.path = path end
            function button:GetPushedTexture() return self.pushed end
            function button:SetPoint(...) self.point = { ... } end
            function button:ClearAllPoints() self.point = nil end
            function button:SetScript(name, callback) self.scripts[name] = callback end
            function button:SetShown(shown)
                local wasShown = self.shown
                self.shown = shown
                if wasShown and not shown and self.scripts.OnHide then self.scripts.OnHide(self) end
            end
            state.button = button
            return button
        end
        equal(frameType, "Frame"); equal(name, nil)
        if state.frame then
            -- Frame oculto de sondagem de texturas (ThemeArt.Verify), distinto do receptor de eventos.
            local probe = { shown = true }
            function probe:Hide() self.shown = false end
            function probe:CreateTexture() state.probeTexture = texture(); return state.probeTexture end
            return probe
        end
        local frame = {}
        frame.SetScript = function(_, scriptType, callback)
            equal(scriptType, "OnEvent"); state.callback = callback
        end
        frame.RegisterEvent = function(_, name) state.registered[name] = true end
        state.frame = frame
        return frame
    end
    -- Print do autoteste: o cliente grava e avisa por evento.
    env.Screenshot = function()
        state.screenshots = (state.screenshots or 0) + 1
        if state.registered.SCREENSHOT_SUCCEEDED then state.fire("SCREENSHOT_SUCCEEDED") end
    end
    setmetatable(env, { __index = function(_, key)
        if key == "NerdWow_Journal" or key == "NerdWow_Settings" or key == "NerdWow_Diagnostics" or key == "NerdWow_SelfTest" or key == "NerdWow_Inventory" then return nil end
        error("API não simulada: " .. key)
    end })
    local namespace = {}
    for _, path in ipairs(order) do loadModule(path, namespace, env) end
    state.fire = function(name, ...)
        assert(state.registered[name], "Evento não registrado: " .. name)
        state.callback(state.frame, name, ...)
        local listener=state.chatEvents
        if listener and listener.events[name] then listener.callback(listener,name,...) end
    end
    state.command = function(argument) env.SlashCmdList.NERDWOW(argument or "") end
    state.compartment = function(button)
        env[metadata.AddonCompartmentFunc]("NerdWow", button or "LeftButton")
    end
    state.respond = function(accept)
        local popup = assert(state.popup, "Confirmação não está aberta")
        state.popup = nil
        if accept then env.StaticPopupDialogs[popup.which].OnAccept(popup) end
    end
    state.start = function()
        state.fire("ADDON_LOADED", "NerdWow")
        state.loadingTextures = nil
        state.fire("PLAYER_ENTERING_WORLD", true, false)
    end
    state.saved = function() return env.NerdWow_Journal end
    state.settings = function() return env.NerdWow_Settings end
    state.diagnostics = function() return env.NerdWow_Diagnostics end
    state.buttonEvent = function(name, ...)
        local callback = state.button.scripts[name]
        if callback then callback(state.button, ...) end
    end
    state.env = env
    state.namespace = namespace
    state.flush = function()
        local callbacks = state.timers
        state.timers = {}
        for _, callback in ipairs(callbacks) do callback() end
    end
    return state
end

test("manifesto de recursos do TOC e BookArt", function()
    local declared, problems = {}, {}
    for path in metadata["X-NerdWow-Assets"]:gmatch("[^,]+") do
        path = path:match("^%s*(.-)%s*$"):gsub("\\", "/")
        assert(not declared[path], "Duplicado: " .. path)
        declared[path] = true
        if sources[path] ~= true then problems[#problems+1] = "Ausente: " .. path end
    end
    for path in pairs(sources) do
        if (path:match("^Art/") or path:match("^Fonts/")) and not declared[path] then
            problems[#problems+1] = "Fora do TOC: " .. path
        end
    end
    for _, art in pairs(core().BookArt) do
        local path = art.path:gsub("\\", "/"):match("^Interface/AddOns/NerdWow/(.+)$") .. ".tga"
        if not declared[path] then problems[#problems+1] = "BookArt: " .. path end
    end
    table.sort(problems)
    assert(#problems == 0, table.concat(problems, "\n"))
end)

test("metadados e carregamento real do TOC", function()
    equal(metadata.Interface, "120107")
    equal(metadata.Title, "NerdWow")
    equal(metadata.Author, "Greg")
    equal(metadata.Version, "0.86.1")
    equal(metadata.SavedVariables, "NerdWow_Journal, NerdWow_Settings, NerdWow_Diagnostics, NerdWow_SelfTest, NerdWow_Inventory")
    equal(#order, 145) -- Arquivos Lua do TOC.
    for _, path in ipairs(order) do assert(not path:find("Tests/", 1, true)) end
    local c = client()
    equal(c.env.SLASH_NERDWOW1, "/nerdwow")
    equal(c.saved(), nil)
    equal(c.registered.QUEST_DETAIL, true)
    equal(c.registered.COMBAT_LOG_EVENT_UNFILTERED, nil)
end)

test("desempenho: comando sem API não tenta medir o jogo",function()
    local c=client()
    c.start()
    c.command("desempenho")
    assert(c.messages[#c.messages]:find("CPU indisponível"))
    local limits=core().Schema.BUDGET
    equal(limits.Total,5*1048576); equal(limits.Journal,4*1048576); equal(limits.Warning,2*1048576)
end)

test("bloco central: comando de emergência persiste a escolha",function()
    local c=client()
    c.start()
    c.command("barras nativas")
    equal(c.settings().actionBarsEnabled,false)
end)

test("SavedVariables só abrem no ADDON_LOADED correto", function()
    local c = client()
    c.fire("ADDON_LOADED", "OutroAddon")
    c.fire("PLAYER_ENTERING_WORLD")
    equal(c.saved(), nil)
    c.command()
    assert(c.messages[1]:find("ainda não inicializado", 1, true))
    c.fire("ADDON_LOADED", "NerdWow")
    equal(#c.saved().events, 0)
    c.fire("ZONE_CHANGED")
    equal(#c.saved().events, 0)
    c.fire("PLAYER_ENTERING_WORLD")
    equal(#c.saved().events, 2)
    c.fire("ADDON_LOADED", "NerdWow")
    equal(#c.saved().events, 2)
end)

test("perfis por especialização: leitura do cliente e eventos reais simulados",function()
    local c=client()
    local ready,index=false,1
    c.env.C_SpecializationInfo={
        IsInitialized=function() return ready end,
        GetNumSpecializationsForClassID=function(id) equal(id,8); return 2 end,
        GetSpecialization=function() return index end,
        GetSpecializationInfo=function(i) return 61+i,"Especialização "..i,"",123+i end,
    }
    c.start()
    local m=c.namespace.Window.profiles
    equal(#m.SpecState().specs,0)
    assert(m.Create("Grupo"))
    assert(m.Shared())
    ready=true
    c.fire("PLAYER_TALENT_UPDATE")
    equal(m.SpecState().specs[1].icon,124)
    equal(m.SpecState().current,62)
    assert(m.SetAutomatic(true))
    assert(m.LinkSpec(63,"Grupo"))
    index=2
    c.fire("PLAYER_SPECIALIZATION_CHANGED","target")
    equal(m.Active(),"Padrão")
    c.inCombat=true
    c.fire("PLAYER_SPECIALIZATION_CHANGED","player")
    equal(m.SpecState().pending,"Grupo")
    index=1
    c.fire("PLAYER_SPECIALIZATION_CHANGED","player")
    equal(m.SpecState().pending,nil)
    index=2
    c.fire("PLAYER_SPECIALIZATION_CHANGED","player")
    equal(m.Active(),"Padrão")
    c.inCombat=false
    c.fire("PLAYER_REGEN_ENABLED")
    equal(m.Active(),"Grupo")
    equal(m.SpecState().pending,nil)
    local notices=#c.messages
    c.fire("PLAYER_SPECIALIZATION_CHANGED","player")
    equal(#c.messages,notices)
    ready=false
    c.fire("PLAYER_TALENT_UPDATE")
    equal(m.Active(),"Grupo")
end)

test("entrada, status pt-BR e ajuda", function()
    local c = client()
    c.start()
    local events = c.saved().events
    equal(events[1].type, "CHARACTER_CONTEXT")
    equal(events[1].payload.realm, "Reino")
    equal(events[2].type, "LOCATION_CHANGED")
    equal(events[2].timestamp, TIME)
    c.command()
    assert(c.messages[1]:find("v0.86.1 | esquema 1 | 2 eventos", 1, true))
    assert(c.messages[1]:find("mudança de local", 1, true))
    assert(c.messages[1]:find("UTC", 1, true))
    assert(c.messages[2]:find("/reload", 1, true))
    c.command(" AJUDA ")
    equal(#c.messages, 3)
end)

test("reload preserva IDs e não duplica o local", function()
    local first = client()
    first.start()
    local c = client(roundtrip(first.saved()))
    c.start()
    equal(#c.saved().events, 3)
    equal(c.saved().events[1].id, first.saved().events[1].id)
    equal(c.saved().events[3].id, A .. ":3")
    equal(c.saved().events[3].type, "CHARACTER_CONTEXT")
end)

test("zonas, interiores, transição de mundo e retorno", function()
    local c = client()
    c.start()
    for _, name in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }) do
        c.fire(name)
    end
    equal(#c.saved().events, 2)
    c.subZone = "Interior"
    c.fire("ZONE_CHANGED_INDOORS")
    equal(#c.saved().events, 3)
    c.fire("PLAYER_LEAVING_WORLD")
    c.zone = "Outra zona"
    c.mapID = 85
    c.fire("ZONE_CHANGED_NEW_AREA")
    equal(#c.saved().events, 3)
    c.fire("PLAYER_ENTERING_WORLD", false, false)
    equal(#c.saved().events, 5)
    c.zone, c.mapID, c.subZone = "Ventobravo", 84, ""
    c.fire("ZONE_CHANGED_NEW_AREA")
    equal(#c.saved().events, 6)
end)

test("conta compartilhada entre personagens", function()
    local first = client()
    first.start()
    local second = client(roundtrip(first.saved()))
    second.guid = B
    second.start()
    equal(#second.saved().events, 4)
    equal(second.saved().events[3].characterKey, B)
    equal(second.saved().events[3].id, B .. ":3")
    local resumed = client(roundtrip(second.saved()))
    resumed.start()
    equal(#resumed.saved().events, 5)
end)

test("dados corrompidos suspendem a captura com aviso e sem sobrescrever", function()
    local saved = rootWith(2)
    saved.events[2].payload = false
    local before = serialize(saved)
    local c = client(saved)
    c.start()
    c.fire("ZONE_CHANGED")
    c.command()
    equal(c.saved(), saved)
    equal(serialize(saved), before)
    assert(c.messages[1]:find("Gravação suspensa", 1, true))
    assert(c.messages[2]:find("Gravação suspensa", 1, true))
end)

test("valores secretos rejeitados e avisos limitados por sessão", function()
    local c = client()
    c.guid = c.secret
    c.start()
    c.fire("ZONE_CHANGED")
    equal(#c.saved().events, 0)
    equal(#c.messages, 1)
    c.guid = A
    c.fire("ZONE_CHANGED")
    equal(#c.saved().events, 2)
    c.mapID = c.secret
    c.fire("ZONE_CHANGED")
    equal(#c.saved().events, 2)
    equal(#c.messages, 1)
end)

test("mapa nil é preservado como ausente; zona inválida não é inventada", function()
    local c = client()
    c.mapID = nil
    c.start()
    equal(c.saved().events[2].payload.mapID, nil)
    c.zone = ""
    c.fire("ZONE_CHANGED")
    equal(#c.saved().events, 2)
    equal(#c.messages, 0)
    equal(#c.diagnostics().entries, 0)
    c.zone, c.mapID = "Outra zona", 85
    c.fire("ZONE_CHANGED_NEW_AREA")
    equal(#c.saved().events, 3)
end)

test("falhas de API e horário indisponível não produzem dados fictícios", function()
    local c = client()
    c.time = nil
    c.start()
    equal(#c.saved().events, 0)
    c.time = TIME
    c.env.C_Map.GetBestMapForUnit = function() error("API indisponível") end
    c.fire("ZONE_CHANGED")
    equal(#c.saved().events, 1)
    equal(c.saved().events[1].type, "CHARACTER_CONTEXT")
    equal(#c.messages, 2)
end)

test("status vazio, data não formatável e aviso de retenção", function()
    local c = client(rootWith(0))
    c.fire("ADDON_LOADED", "NerdWow")
    c.command()
    assert(c.messages[1]:find("nenhum, sem horário", 1, true))
    c.fire("PLAYER_ENTERING_WORLD")
    c.env.date = function() error("data fora do intervalo") end
    c.command()
    assert(c.messages[3]:find("indisponível", 1, true))
    local oversized = client(rootWith(5002))
    oversized.fire("ADDON_LOADED", "NerdWow")
    equal(#oversized.saved().events, 5000)
    assert(oversized.messages[1]:find("2 eventos descartados", 1, true))
end)

test("sincronizar pede confirmação pt-BR antes de recarregar", function()
    local c = client()
    c.start()
    local before = serialize(c.saved())
    c.command(" SINCRONIZAR ")
    equal(c.popupRequests, 1)
    equal(c.reloads, 0)
    equal(#c.messages, 0)
    local dialog = c.env.StaticPopupDialogs[c.popup.which]
    equal(dialog.text, c.namespace.Text.syncConfirmation)
    assert(dialog.text:find("interface será recarregada", 1, true))
    assert(dialog.text:find("gravar o diário", 1, true))
    equal(dialog.button1, "Sincronizar")
    equal(dialog.button2, "Cancelar")
    equal(dialog.hideOnEscape, true)
    equal(dialog.timeout, 0)
    c.respond(true)
    equal(c.reloads, 1)
    equal(serialize(c.saved()), before)
end)

test("recarga dos quadros pede clique e revalida combate e escolha", function()
    local c=client()
    local pending=true
    c.namespace.UnitFrame={list={{ReloadNeeded=function() return pending end}}}
    local request=c.namespace.Wow.RequestUnitReload
    request()
    equal(c.popup.which,"NERDWOW_UNIT_RELOAD")
    c.respond(false); equal(c.reloads,0)
    request(); pending=false; c.respond(true); equal(c.reloads,0)
    pending=true
    request(); c.env.InCombatLockdown=function() return true end
    c.respond(true); equal(c.reloads,0)
    c.env.InCombatLockdown=function() return false end
    request(); c.respond(true); equal(c.reloads,1)
end)

test("cancelar sincronização não recarrega nem altera o diário", function()
    local c = client()
    c.start()
    local before = serialize(c.saved())
    c.command("sincronizar")
    c.respond(false)
    equal(c.reloads, 0)
    equal(serialize(c.saved()), before)
end)

-- 0.25.0: ação de atalho "Abrir o menu do addon" (Bindings.xml): seção própria do NerdWow, sem tecla padrão, nome nas
-- globais BINDING_* e o corpo abrindo e fechando o livro de Configurações.
test("Bindings.xml declara o atalho do menu do addon sem tecla padrão e alterna o livro", function()
    local xml = assert(sources["Bindings.xml"], "Bindings.xml ausente")
    local bindings = {}
    for attributes, body in xml:gmatch("<Binding%s+([^>]*)>(.-)</Binding>") do bindings[#bindings + 1] = { attributes = attributes, body = body } end
    -- 0.27.0: o segundo atalho abre os itens da conta, também sem tecla padrão. 0.33.0: o terceiro, o organizador dos bancos.
    equal(#bindings, 8)
    local organizer = bindings[3]
    equal(organizer.attributes:match('name="([^"]+)"'), "NERDWOW_BANK_ORGANIZER")
    equal(organizer.attributes:find("default", 1, true), nil)
    local binding = bindings[1]
    local items = bindings[2]
    equal(items.attributes:match('name="([^"]+)"'), "NERDWOW_ACCOUNT_ITEMS")
    equal(items.attributes:match('category="([^"]+)"'), "BINDING_HEADER_NERDWOW")
    equal(items.attributes:find("default", 1, true), nil)
    equal(binding.attributes:match('name="([^"]+)"'), "NERDWOW_ADDON_MENU")
    equal(binding.attributes:match('category="([^"]+)"'), "BINDING_HEADER_NERDWOW")
    equal(binding.attributes:find("default", 1, true), nil)
    local c = client()
    c.start()
    equal(c.env.BINDING_HEADER_NERDWOW, "NerdWow")
    equal(c.env.BINDING_NAME_NERDWOW_ADDON_MENU, "Abrir o menu do addon")
    local run = assert(loadstring(binding.body, "Bindings.xml"))
    setfenv(run, c.env)
    -- O livro real (desenho e teclado) é exercitado na cena dos cantos; aqui, só o caminho do atalho até UI.Toggle.
    local config = c.namespace.ConfigurationUI
    local open, calls = false, {}
    config.IsOpen = function() return open end
    config.Open = function() calls[#calls + 1] = "open"; open = true; return true end
    config.Close = function() calls[#calls + 1] = "close"; open = false end
    run(); run(); run()
    equal(table.concat(calls, ","), "open,close,open")
    equal(c.env.BINDING_NAME_NERDWOW_ACCOUNT_ITEMS, "Abrir os itens da conta")
    local toggles = 0
    c.namespace.AccountItemsUI.Toggle = function() toggles = toggles + 1; return true end
    local runItems = assert(loadstring(items.body, "Bindings.xml")); setfenv(runItems, c.env)
    runItems(); equal(toggles, 1)
    equal(c.env.BINDING_NAME_NERDWOW_BANK_ORGANIZER, "Abrir o organizador dos bancos")
    local opened = 0
    c.namespace.BankOrganizerWindow.Toggle = function() opened = opened + 1; return true end
    local runOrganizer = assert(loadstring(organizer.body, "Bindings.xml")); setfenv(runOrganizer, c.env)
    runOrganizer(); equal(opened, 1)
    local economy = bindings[4]
    equal(economy.attributes:match('name="([^"]+)"'), "NERDWOW_ECONOMY")
    equal(economy.attributes:match('category="([^"]+)"'), "BINDING_HEADER_NERDWOW")
    equal(economy.attributes:find("default", 1, true), nil)
    equal(c.env.BINDING_NAME_NERDWOW_ECONOMY, "Personagens e economia")
    local economyCalls = 0
    c.namespace.EconomyUI.Toggle = function() economyCalls = economyCalls + 1; return true end
    local runEconomy = assert(loadstring(economy.body, "Bindings.xml")); setfenv(runEconomy, c.env)
    runEconomy(); c.command("economia"); c.command("eco")
    equal(economyCalls, 3)
    equal(bindings[5].attributes:match('name="([^"]+)"'),"NERDWOW_COLLECTIONS")
    assert(not bindings[5].attributes:find("default"))
    local calls=0
    c.namespace.CollectionsUI.Toggle=function() calls=calls+1 end
    local toggle=assert(loadstring(bindings[5].body)); setfenv(toggle,c.env)
    toggle(); c.command("colecoes"); equal(calls,2)
    equal(bindings[6].attributes:match('name="([^"]+)"'),"NERDWOW_QUESTS")
    assert(not bindings[6].attributes:find("default"))
    c.namespace.QuestWindow.Toggle=function() calls=calls+1 end
    toggle=assert(loadstring(bindings[6].body)); setfenv(toggle,c.env)
    toggle(); c.command("missoes"); equal(calls,4)
    assert(bindings[7].attributes:find("NERDWOW_PROFESSIONS",1,true))
    assert(not bindings[7].attributes:find("default"))
    c.namespace.ProfessionWindow.Toggle=function() calls=calls+1 end
    toggle=assert(loadstring(bindings[7].body)); setfenv(toggle,c.env)
    toggle(); equal(calls,5)
    assert(bindings[8].attributes:find("NERDWOW_CHAT",1,true))
    assert(not bindings[8].attributes:find("default"))
    c.namespace.ChatUI.Toggle=function() calls=calls+1 end
    toggle=assert(loadstring(bindings[8].body)); setfenv(toggle,c.env)
    toggle(); equal(calls,6)
end)

test("TOC resolve callback do compartimento para a mesma confirmação", function()
    equal(metadata.AddonCompartmentFunc, "NerdWow_OnAddonCompartmentClick")
    for _, button in ipairs({ "LeftButton", "RightButton" }) do
        local c = client()
        c.start()
        local before = serialize(c.saved())
        equal(type(c.env[metadata.AddonCompartmentFunc]), "function")
        c.compartment(button)
        equal(c.popupRequests, 1)
        equal(c.reloads, 0)
        c.respond(true)
        equal(c.reloads, 1)
        equal(serialize(c.saved()), before)
        local count = 0
        for _ in pairs(c.registered) do count = count + 1 end
        -- 0.19.0: +2 eventos de print do autoteste (SCREENSHOT_SUCCEEDED e SCREENSHOT_FAILED).
        -- 0.20.0: +2 eventos do sentinela passivo (ADDON_ACTION_BLOCKED e ADDON_ACTION_FORBIDDEN).
        -- 0.81.0: +2 eventos da troca de perfil por especialização.
        equal(count, 47); equal(c.registered.PLAYER_SPECIALIZATION_CHANGED, true); equal(c.registered.PLAYER_TALENT_UPDATE, true)
        equal(c.registered.SCREENSHOT_SUCCEEDED, true); equal(c.registered.SCREENSHOT_FAILED, true)
        equal(c.registered.ADDON_ACTION_BLOCKED, true); equal(c.registered.ADDON_ACTION_FORBIDDEN, true)
        equal(c.registered.BAG_SLOT_FLAGS_UPDATED, true); equal(c.registered.MERCHANT_SHOW, true); equal(c.registered.PLAYER_MONEY, true)
    end
end)

test("combate recusa comando e compartimento sem abrir confirmação", function()
    local c = client()
    c.start()
    local before = serialize(c.saved())
    c.inCombat = true
    c.command("sincronizar")
    c.compartment()
    equal(c.popupRequests, 0)
    equal(c.reloads, 0)
    equal(#c.messages, 2)
    for _, message in ipairs(c.messages) do
        assert(message:find(c.namespace.Text.syncCombat, 1, true))
    end
    equal(serialize(c.saved()), before)
end)

test("combate iniciado durante confirmação impede o reload sem agendamento", function()
    local c = client()
    c.start()
    local before = serialize(c.saved())
    c.compartment()
    c.inCombat = true
    c.respond(true)
    equal(c.reloads, 0)
    assert(c.messages[1]:find(c.namespace.Text.syncCombat, 1, true))
    c.inCombat = false
    equal(c.reloads, 0)
    equal(serialize(c.saved()), before)
    c.command("sincronizar")
    c.respond(true)
    equal(c.reloads, 1)
end)

test("ajuda cita sincronizar e comando não depende de diário válido", function()
    local c = client(false)
    c.start()
    c.command("ajuda")
    assert(c.messages[#c.messages]:find("/nerdwow sincronizar", 1, true))
    c.command("sincronizar")
    equal(c.reloads, 0)
    c.respond(true)
    equal(c.reloads, 1)
    equal(c.saved(), false)
end)

test("confirmação indisponível informa falha sem recarregar", function()
    local c = client()
    c.start()
    c.popupUnavailable = true
    c.command("sincronizar")
    equal(c.reloads, 0)
    equal(c.popup, nil)
    assert(c.messages[1]:find(c.namespace.Text.syncUnavailable, 1, true))
end)

local function near(actual, expected)
    assert(math.abs(actual - expected) < 0.000001,
        "esperado aproximadamente " .. tostring(expected) .. ", obtido " .. tostring(actual))
end
local function tooltipText(c)
    c.buttonEvent("OnEnter")
    return table.concat(c.tooltipLines, "\n")
end

test("configuração ausente ou de tipo errado recebe padrões sem API do jogo", function()
    local settings = core().Settings
    for _, value in ipairs({ false, 7, "inválida" }) do
        local handle, root, repaired = settings.Open(value)
        equal(root.schemaVersion, 1)
        equal(root.minimapHidden, false)
        equal(root.minimapAngle, 225)
        equal(#repaired, 1)
        equal(repaired[1], "root")
        equal(handle.Get().minimapAngle, 225)
    end
    local _, root, repaired = settings.Open(nil)
    equal(root.minimapAngle, 225)
    equal(#repaired, 0)
end)

test("voz: migra uma vez e conserva a escolha posterior",function()
    local S=core().Settings
    local _,root=S.Open({schemaVersion=1,statusNarrate=true,orgSpeak=true,profiles={A={values={orgSpeak=true,statusNarrate=true}}}})
    assert(root.statusNarrate==false and root.orgSpeak==false and root.profiles.A.values.orgSpeak==false)
    root.statusNarrate=true
    local handle=S.Open(root)
    assert(handle.Read("statusNarrate"))
end)

-- 0.22.0: padrão de tema Nerdistórias com automático desligado; migração themeDefaults (Configuração-e-Minimapa.md).
test("padrão de tema: instalação nova e Restaurar padrões levam ao Nerdistórias fixo", function()
    local handle, root = core().Settings.Open(nil)
    equal(root.theme, "nerdistorias"); equal(root.themeAuto, false); equal(root.themeDefaults, 2)
    handle.Set("theme", "horde"); handle.Set("themeAuto", true)
    assert(handle.Reset({ "theme", "themeAuto" }))
    equal(handle.Read("theme"), "nerdistorias"); equal(handle.Read("themeAuto"), false)
end)

test("migração do padrão de tema: só quem estava no padrão antigo passa ao Nerdistórias", function()
    local S = core().Settings
    -- Padrão antigo gravado por extenso ou implícito (campo ausente): passa ao Nerdistórias fixo.
    for _, saved in ipairs({ { schemaVersion = 1, themeAuto = true, theme = "neutral" }, { schemaVersion = 1 },
        { schemaVersion = 1, theme = "auto" } }) do
        local _, root, repaired = S.Open(saved)
        equal(root.theme, "nerdistorias"); equal(root.themeAuto, false); equal(root.themeDefaults, 2); equal(#repaired, 0)
    end
    -- Tema escolhido (automático desligado) e automático ligado de propósito com outro tema: mantidos.
    local _, chosen = S.Open({ schemaVersion = 1, themeAuto = false, theme = "neutral" })
    equal(chosen.theme, "neutral"); equal(chosen.themeAuto, false)
    local _, horde = S.Open({ schemaVersion = 1, theme = "horde" }) -- formato até a 0.16.x: tema fixo
    equal(horde.theme, "horde"); equal(horde.themeAuto, false)
    local _, auto = S.Open({ schemaVersion = 1, themeAuto = true, theme = "druid" })
    equal(auto.theme, "druid"); equal(auto.themeAuto, true)
    -- Cada perfil segue a mesma regra; o padrão antigo implícito é gravado por extenso.
    local _, root = S.Open({ schemaVersion = 1, profiles = {
        ["Padrão"] = { values = {} }, Raide = { values = { theme = "alliance" } },
        Fixo = { values = { themeAuto = false } } } })
    equal(root.profiles["Padrão"].values.theme, "nerdistorias"); equal(root.profiles["Padrão"].values.themeAuto, false)
    equal(root.profiles.Raide.values.theme, "alliance"); equal(root.profiles.Raide.values.themeAuto, true)
    equal(root.profiles.Fixo.values.theme, "neutral"); equal(root.profiles.Fixo.values.themeAuto, false)
    -- Roda uma vez: depois de migrado, Neutro com automático é escolha do jogador e fica.
    local _, again = S.Open({ schemaVersion = 1, themeAuto = true, theme = "neutral", themeDefaults = 2 })
    equal(again.theme, "neutral"); equal(again.themeAuto, true)
    roundtrip(root)
end)

test("configuração válida preserva extras e Get devolve uma cópia", function()
    local root = { schemaVersion = 1, minimapHidden = true, minimapAngle = 12.5, dialogEnabled = true,
        themeAuto=true,theme="neutral",speechSpeed=60,numberHotkeys=true,textSize=100,cameraEnabled=true,cameraIntensity=3,hideGameUI=true,merchantEnabled=true,
        bagEnabled=true,bagGrid="single",bagMode="grouped",bagColumns=10,bagSlotSize=100,bagItemLevel=true,bagNewItems=true,bagJunkMark=true,
        -- 0.53.0: aba Bolsas da janela Bolsas e profissões (Configuration/BagOptions.lua).
        bagView="bag",bagSort="pos",bagEmpty=true,
        interfaceScale=100,pieceAlpha=100,gridSnap=true,pairMove=true,detailDwell=.6,cornersEnabled=true,cornerLeft1="menu",cornerLeft2="about",cornerLeft3="none",cornerLeft4="none",cornerLeft5="none",
        cornerRight1="bags",cornerRight2="quests",cornerRight3="collections",cornerRight4="achievements",cornerRight5="none",
        taintLogAlways=false, sentinelEnabled=true, reduceMotion=false, fairyDust=true, themeDefaults=2, voiceOptIn=1, glassOpacity=88, glassFrost="medium",
        -- 0.24.0: capítulo Notificações.
        ntfEnabled=true,ntfDuration=6.5,ntfMax=4,ntfTypewriter=true,ntfCombat=false,ntfSound=false,ntfTalk=true,ntfQuest=true,ntfWhisper=true,
        ntfLoot=true,ntfLootQuality="1",ntfGroup=true,ntfProf=true,ntfExplore=true,ntfLevel=true,ntfHideAchievementAlert=false,
        -- 0.26.0: capítulo Minimapa. 0.26.2: minimapPing saiu do catálogo; o valor antigo gravado fica intocado e não é reparado.
        minimapEnabled=true,minimapSize=100,minimapZoomOnEnter="keep",minimapZone=true,minimapTracking=true,minimapCalendar=true,
        minimapZoomButtons=true,minimapMail=true,minimapCompartment=true,minimapPing=true,minimapClock=true,minimapClockFormat="game",
        minimapCoords=true,minimapCoordsFormat="game",minimapNatives="hide",
        -- 0.27.0: itens da conta (Configuration/InventoryOptions.lua).
        invTooltip=true,invTipLines=6,invSort="type",invFilters="",invTracked="",
        -- 0.28.0: organizar os bancos (grupos prontos quando orgGroups é vazio).
        orgGroups="",orgTabs="",orgCats="",orgGuildModes="",orgOrder="",orgCarry="bolsas",orgGather="",orgSpeak=false,orgStepMode="auto",orgButton=true,orgTabLook=false,orgTabLookBlocked="",orgPace=.35,orgPaceGuild=.8,
        -- 0.55.0: estado lembrado das janelas (Integration/Window.lua, Window.Keep).
        winState="",chatTab=1,chatPinned=false,
        chatTs="hm",chatTagStyle="brackets",chatAbbr=true,chatBrackets=false,chatClass=true,chatBright=false,
        chatRealm=false,chatText="game",chatMention=true,chatWords="",chatSize=100,chatDensity="normal",
        chatBgA=0,chatFrameA=100,chatShadow=true,
        actionBarsEnabled=true,playerFrameEnabled=true,targetFrameEnabled=true,targetExtras=false,actionRows="3",petBar="on",stanceBar="on",petRowScale=100,petRowGap=100,petRowKeys=true,petRowEmpty="hide",petRowFade="follow",petEmptyRead=true,chatPlaced=true,
        actionRow1Scale=100,actionRow1Gap=100,actionRow1Keys=true,actionRow1Empty="game",actionRow1Fade="follow",
        actionRow2Scale=100,actionRow2Gap=100,actionRow2Keys=true,actionRow2Empty="game",actionRow2Fade="follow",
        actionRow3Scale=100,actionRow3Gap=100,actionRow3Keys=true,actionRow3Empty="game",actionRow3Fade="follow",
        fade=false,fadeCombat=true,fadeTarget=true,fadeJoin="any",fadeWhat="all",fadeHover=true,
        fadeAlpha=25,fadeTime=400,fadeDelay=1.5,
        barTextPlayerHealth="both",barTextPlayerPower="both",barTextTargetHealth="both",barTextTargetPower="both",
        barTextNumbers="short",barTextPosition="sides",statusXP=false,statusRep=false,statusXPText=false,statusNarrate=false,
        extension = { keep = true } }
    local before = serialize(root)
    local handle, returned, repaired = core().Settings.Open(root)
    equal(returned, root)
    equal(#repaired, 0)
    equal(serialize(root), before)
    local snapshot = handle.Get()
    snapshot.minimapAngle = 300
    equal(root.minimapAngle, 12.5)
end)

test("recuperação da configuração é restrita ao campo inválido", function()
    for _, field in ipairs({ "schemaVersion", "minimapHidden", "minimapAngle" }) do
        local root = { schemaVersion = 1, minimapHidden = true, minimapAngle = 20, dialogEnabled = true, extra = "preservar" }
        root[field] = "inválido"
        local _, returned, repaired = core().Settings.Open(root)
        equal(returned, root)
        equal(#repaired, 1)
        equal(repaired[1], field)
        equal(root.extra, "preservar")
        equal(root.minimapHidden, field ~= "minimapHidden")
        equal(root.minimapAngle, field == "minimapAngle" and 225 or 20)
        equal(root.schemaVersion, 1)
    end
    local root = { schemaVersion = 99, minimapHidden = true, minimapAngle = 20 , dialogEnabled = true}
    local _, _, repaired = core().Settings.Open(root)
    equal(repaired[1], "schemaVersion")
    equal(root.minimapHidden, true)
    equal(root.minimapAngle, 20)
end)

test("campos ausentes e todos os limites de ângulo recuperam só o necessário", function()
    for _, angle in ipairs({ -1, 360, math.huge, -math.huge, 0 / 0, false }) do
        local root = { schemaVersion = 1, minimapHidden = true, minimapAngle = angle , dialogEnabled = true}
        local _, _, repaired = core().Settings.Open(root)
        equal(root.minimapAngle, 225)
        equal(root.minimapHidden, true)
        equal(#repaired, 1)
    end
    for _, field in ipairs({ "schemaVersion", "minimapHidden", "minimapAngle" }) do
        local root = { schemaVersion = 1, minimapHidden = true, minimapAngle = 0 , dialogEnabled = true}
        root[field] = nil
        local _, _, repaired = core().Settings.Open(root)
        equal(#repaired, 0)
    end
    for _, angle in ipairs({ 0, 359.999 }) do
        local _, root, repaired = core().Settings.Open({ schemaVersion = 1, minimapHidden = false, minimapAngle = angle , dialogEnabled = true})
        equal(root.minimapAngle, angle)
        equal(#repaired, 0)
    end
end)

test("mutação da configuração valida entradas e persiste visibilidade e ângulo", function()
    local handle, root = core().Settings.Open(nil)
    for _, value in ipairs({ false, -1, 360, math.huge, 0 / 0 }) do
        local before = serialize(root)
        local ok, code = handle.SetAngle(value)
        equal(ok, nil); equal(code, "invalid_angle")
        equal(serialize(root), before)
    end
    equal(handle.SetAngle(nil), nil)
    assert(handle.SetAngle(90.5))
    equal(handle.ToggleHidden(), true)
    local resumed = core().Settings.Open(roundtrip(root))
    equal(resumed.Get().minimapAngle, 90.5)
    equal(resumed.Get().minimapHidden, true)
    equal(resumed.ToggleHidden(), false)
end)

test("posição circular usa borda e ângulo em todos os quadrantes", function()
    local geometry = core().MinimapButton
    for _, entry in ipairs({ { 0, 108, 0 }, { 90, 0, 108 }, { 180, -108, 0 }, { 270, 0, -108 } }) do
        local x, y = geometry.Position(entry[1], 200, 200, "ROUND")
        near(x, entry[2]); near(y, entry[3])
    end
    for angle = 0, 359 do
        local x, y = geometry.Position(angle, 200, 200, "ROUND")
        near(x * x + y * y, 108 * 108)
    end
end)

test("posição quadrada percorre lados e cantos sem virar um círculo", function()
    local geometry = core().MinimapButton
    for angle = 0, 359 do
        local x, y = geometry.Position(angle, 200, 200, "SQUARE")
        near(math.max(math.abs(x), math.abs(y)), 108)
    end
    local x, y = geometry.Position(45, 200, 200, "SQUARE")
    near(x, 108); near(y, 108)
    x, y = geometry.Position(225, 200, 200, "SQUARE")
    near(x, -108); near(y, -108)
end)

test("ângulo inverte a posição em tamanhos diferentes e formato desconhecido", function()
    local geometry = core().MinimapButton
    for _, shape in ipairs({ "ROUND", "SQUARE" }) do
        for angle = 1, 359 do
            local x, y = geometry.Position(angle, 300, 120, shape)
            near(geometry.Angle(x, y, 300, 120), angle)
        end
    end
    local x, y = geometry.Position(40, 200, 200, "UNKNOWN")
    local expectedX, expectedY = geometry.Position(40, 200, 200, "ROUND")
    near(x, expectedX); near(y, expectedY)
    equal(geometry.Angle(0, 0, 200, 200), nil)
end)

test("gesto diferencia clique, limiar de arrasto, retorno e cancelamento", function()
    local gesture = core().MinimapButton.NewGesture()
    equal(gesture.Release(), nil)
    equal(gesture.Move(20, 20), false)
    gesture.Press(0, 0)
    equal(gesture.Move(3, 0), false)
    equal(gesture.Release(), "click")
    gesture.Press(0, 0)
    equal(gesture.Move(4, 0), true)
    equal(gesture.Move(0, 0), true)
    equal(gesture.Release(), "drag")
    gesture.Press(10, 10)
    gesture.Move(30, 30)
    gesture.Cancel()
    equal(gesture.Release(), nil)
end)

test("botão tem máscara circular, moldura e estados nativos", function()
    local c = client()
    c.start()
    equal(c.button.width, 32); equal(c.button.height, 32)
    equal(c.button.level, 13)
    equal(c.button.mask.path, "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    equal(c.button.textures[2].path, "Interface\\Icons\\INV_Misc_Book_09")
    equal(c.button.textures[2].mask, c.button.mask)
    equal(c.button.textures[3].path, "Interface\\Minimap\\MiniMap-TrackingBorder")
    equal(c.button.highlight.path, "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    equal(c.button.highlight.mode, "ADD")
    equal(c.button.pushed.path, "Interface\\Buttons\\UI-Quickslot-Depress")
    equal(c.button.pushed.mask, c.button.mask)
    equal(c.button.scripts.OnUpdate, nil)
    c.buttonEvent("OnMouseDown", "LeftButton")
    equal(c.button.textures[2].vertexColor[1], 0.65)
    assert(c.button.scripts.OnUpdate)
    c.buttonEvent("OnMouseUp", "LeftButton")
    equal(c.button.textures[2].vertexColor[1], 1)
    equal(c.button.scripts.OnUpdate, nil)
end)

test("clique do botão usa Sincronizar e preserva bloqueio em combate", function()
    local c = client()
    c.start()
    local before = serialize(c.saved())
    c.buttonEvent("OnMouseDown", "LeftButton")
    c.buttonEvent("OnMouseUp", "LeftButton")
    equal(c.popupRequests, 1); equal(c.reloads, 0)
    c.respond(false)
    c.inCombat = true
    c.buttonEvent("OnMouseDown", "LeftButton")
    c.buttonEvent("OnMouseUp", "LeftButton")
    equal(c.popupRequests, 1); equal(c.reloads, 0)
    assert(c.messages[#c.messages]:find(c.namespace.Text.syncCombat, 1, true))
    c.buttonEvent("OnMouseDown", "RightButton")
    c.buttonEvent("OnMouseUp", "RightButton")
    equal(c.popupRequests, 1)
    c.inCombat = false
    c.buttonEvent("OnMouseDown", "LeftButton")
    c.buttonEvent("OnMouseUp", "LeftButton", false)
    equal(c.popupRequests, 1)
    equal(serialize(c.saved()), before)
end)

test("arrastar salva posição, não sincroniza e não modifica o diário", function()
    local c = client()
    c.start()
    local before = serialize(c.saved())
    c.buttonEvent("OnMouseDown", "LeftButton")
    c.cursorX, c.cursorY = 600, 300
    c.buttonEvent("OnUpdate")
    near(c.settings().minimapAngle, 0)
    c.buttonEvent("OnEnter")
    equal(c.tooltipVisible, nil)
    near(c.button.point[4], 107); near(c.button.point[5], 0)
    c.buttonEvent("OnMouseUp", "LeftButton")
    equal(c.popupRequests, 0)
    equal(c.button.scripts.OnUpdate, nil)
    equal(serialize(c.saved()), before)
    -- O clique seguinte continua funcionando depois do arrasto.
    c.buttonEvent("OnMouseDown", "LeftButton")
    c.buttonEvent("OnMouseUp", "LeftButton")
    equal(c.popupRequests, 1)
end)

test("arrastar respeita escala e borda quadrada; resize reposiciona", function()
    local c = client()
    c.scale = 2
    c.shape = "SQUARE"
    c.cursorX, c.cursorY = 800, 600
    c.start()
    c.buttonEvent("OnMouseDown", "LeftButton")
    c.cursorX, c.cursorY = 1000, 800
    c.buttonEvent("OnUpdate")
    near(c.settings().minimapAngle, 45)
    near(c.button.point[4], 107); near(c.button.point[5], 107)
    c.buttonEvent("OnMouseUp", "LeftButton")
    c.width, c.height = 300, 100
    c.resize()
    near(c.button.point[4], 158); near(c.button.point[5], 58)
    equal(c.popupRequests, 0)
end)

test("ausência de GetMinimapShape usa borda redonda", function()
    local c = client(nil, { schemaVersion = 1, minimapHidden = false, minimapAngle = 45 , dialogEnabled = true})
    c.env.GetMinimapShape = false
    c.start()
    near(c.button.point[4], 107 / math.sqrt(2))
    near(c.button.point[5], 107 / math.sqrt(2))
end)

-- 0.56.4: /nerdwow novos mostra, por bolsa, a marca do jogo, os já vistos e o brilho (roteiro manual dos itens novos).
-- 0.57.1: também o que os botões mostram de fato, por região, as casas sem autorização e a linha do tempo da entrada.
test("novos lista por bolsa a regra, as regiões de brilho visíveis e a linha do tempo da entrada", function()
    local c = client()
    c.start()
    local T = c.namespace.Text
    local count = #c.messages
    c.command("novos")
    equal(#c.messages, count + 1)
    assert(c.messages[#c.messages]:find(T.newItemsUnavailable, 1, true), c.messages[#c.messages])
    c.namespace.NewItemsAPI.Report = function()
        return { enabled = true, open = false, remembered = 3, bytes = 48, stored = false, pruned = 0,
            bags = { { name = "Mochila", game = 2, seen = 1, wait = 0, glow = 1, lit = 24, unauthorized = 24,
                    regions = { BattlepayItemTexture = 24 }, list = { "0:1 BattlepayItemTexture" } },
                { name = "Bolsa de reagentes", game = 0, seen = 0, wait = 0, glow = 0, lit = 0, unauthorized = 0, regions = {}, list = {} } },
            timeline = { kind = "login", stages = { { s = "entrada", t = 0, game = 0, items = 0, guid = 0, wait = 0, lit = 0, unauth = 0 },
                { s = "pintura", t = 1250, game = 2, items = 30, guid = 28, wait = 2, lit = 24, unauth = 24 } } } }
    end
    count = #c.messages
    c.command(" NOVOS ")
    equal(#c.messages, count + 10)
    assert(c.messages[count + 1]:find(string.format(T.newItemsHeader, T.newItemsOn, T.newItemsClosed, 3, 48), 1, true))
    assert(c.messages[count + 2]:find(T.newItemsNoStore, 1, true))
    assert(c.messages[count + 3]:find("Mochila: 2 novos para o jogo, 1 já vistos pelo NerdWow, 0 esperando GUID, 1 com brilho pela regra.", 1, true), c.messages[count + 3])
    assert(c.messages[count + 4]:find("casas com brilho visível: 24 (24 sem autorização)", 1, true), c.messages[count + 4])
    assert(c.messages[count + 4]:find("BattlepayItemTexture 24", 1, true), c.messages[count + 4])
    assert(c.messages[count + 5]:find("sem autorização: 0:1 BattlepayItemTexture", 1, true), c.messages[count + 5])
    assert(c.messages[count + 6]:find("Bolsa de reagentes: 0 novos", 1, true))
    assert(c.messages[count + 7]:find("casas com brilho visível: 0 (0 sem autorização)", 1, true))
    assert(c.messages[count + 8]:find("Última entrada no mundo (login):", 1, true), c.messages[count + 8])
    assert(c.messages[count + 10]:find("primeira pintura +1.3 s: 2 marcados pelo jogo, 30 casas com item (28 com GUID), 2 esperando GUID, 24 com brilho visível (24 sem autorização).", 1, true), c.messages[count + 10])
    c.command("ajuda")
    assert(c.messages[#c.messages]:find("novos", 1, true) or table.concat(c.messages, "\n"):find("/nerdwow novos", 1, true))
end)

test("botao alterna visibilidade salva e restaura posição no próximo carregamento", function()
    local c = client()
    c.command("botao")
    assert(c.messages[1]:find(c.namespace.Text.buttonNotReady, 1, true))
    c.start()
    local before = serialize(c.saved())
    c.command(" BOTAO ")
    equal(c.button.shown, false); equal(c.settings().minimapHidden, true)
    local nextClient = client(roundtrip(c.saved()), roundtrip(c.settings()))
    nextClient.start()
    equal(nextClient.button.shown, false)
    near(nextClient.button.point[4], c.button.point[4])
    near(nextClient.button.point[5], c.button.point[5])
    nextClient.command("botao")
    equal(nextClient.button.shown, true)
    equal(nextClient.settings().minimapHidden, false)
    c.command("ajuda")
    assert(c.messages[#c.messages]:find("/nerdwow botao", 1, true))
    equal(serialize(c.saved()), before)
end)

test("ocultar cancela arrasto, remove atualização e fecha apenas sua dica", function()
    local c = client()
    c.start()
    c.buttonEvent("OnEnter")
    equal(c.tooltipVisible, true)
    c.buttonEvent("OnMouseDown", "LeftButton")
    c.command("botao")
    equal(c.tooltipVisible, false)
    equal(c.button.scripts.OnUpdate, nil)
    c.command("botao")
    c.buttonEvent("OnMouseUp", "LeftButton")
    equal(c.popupRequests, 0)
    c.tooltipOwner, c.tooltipVisible = {}, true
    c.command("botao")
    equal(c.tooltipVisible, true)
end)

test("dica mostra versão, totais, pendentes, UTC e instruções em pt-BR", function()
    local c = client()
    c.start()
    local text = tooltipText(c)
    for _, expected in ipairs({ "NerdWow v0.86.1", "Eventos no diário: 2",
        "Novos desta sessão aguardando gravação: 2", "Último evento:", "UTC",
        "Clique esquerdo: sincronizar", "Arraste com o botão esquerdo" }) do
        assert(text:find(expected, 1, true), expected)
    end
    c.subZone = "Interior"
    c.fire("ZONE_CHANGED_INDOORS")
    assert(table.concat(c.tooltipLines, "\n"):find("Eventos no diário: 3", 1, true))
    assert(table.concat(c.tooltipLines, "\n"):find("aguardando gravação: 3", 1, true))
end)

test("dica de diário bloqueado mostra causa sem inventar contagens", function()
    local c = client(false)
    c.start()
    local text = tooltipText(c)
    assert(text:find("Gravação suspensa", 1, true))
    assert(text:find("raiz do diário ausente ou inválida", 1, true))
    assert(not text:find("Eventos no diário:", 1, true))
    assert(not text:find("aguardando gravação:", 1, true))
    assert(text:find("Clique esquerdo", 1, true))
end)

test("pendentes ignoram falhas e duplicatas e não zeram ao aceitar confirmação", function()
    local c = client()
    c.start()
    c.fire("ZONE_CHANGED")
    c.zone = ""
    c.fire("ZONE_CHANGED")
    assert(tooltipText(c):find("aguardando gravação: 2", 1, true))
    c.command("sincronizar")
    c.respond(true)
    assert(tooltipText(c):find("aguardando gravação: 2", 1, true))
    local resumed = client(roundtrip(c.saved()), roundtrip(c.settings()))
    resumed.start()
    local text = tooltipText(resumed)
    assert(text:find("Eventos no diário: 3", 1, true))
    assert(text:find("aguardando gravação: 1", 1, true))
end)

test("pendentes representam apenas os eventos novos ainda retidos", function()
    local c = client(rootWith(4999))
    c.start()
    assert(tooltipText(c):find("Eventos no diário: 5000", 1, true))
    assert(tooltipText(c):find("aguardando gravação: 2", 1, true))
    for index = 1, 5001 do
        c.subZone = tostring(index)
        c.fire("ZONE_CHANGED")
    end
    assert(tooltipText(c):find("aguardando gravação: 5000", 1, true))
    equal(c.saved().schemaVersion, 1)
end)

test("configuração inválida avisa e preserva diário e valores válidos", function()
    local root = { schemaVersion = 1, minimapHidden = true, minimapAngle = -1, dialogEnabled = true, extra = "guardar" }
    local saved = rootWith(3)
    local before = serialize(saved)
    local c = client(saved, root)
    c.fire("ADDON_LOADED", "NerdWow")
    equal(c.settings(), root)
    equal(root.minimapHidden, true)
    equal(root.minimapAngle, 225)
    equal(root.extra, "guardar")
    equal(#c.messages, 1)
    assert(c.messages[1]:find("posição do botão", 1, true))
    equal(serialize(saved), before)
    equal(c.button.shown, false)
    local first = client(nil, nil, true)
    first.fire("ADDON_LOADED", "NerdWow")
    equal(first.settings().schemaVersion, 1)
    equal(#first.messages, 0)
end)

local questSuite = assert(loadstring(sources["Tests/Quests.lua"], "@Tests/Quests.lua"))
local estimate = questSuite({ test = test, equal = equal, core = core, client = client,
    serialize = serialize, roundtrip = roundtrip, tooltipText = tooltipText, A = A, B = B, TIME = TIME })
local gossipSuite = assert(loadstring(sources["Tests/Gossip.lua"], "@Tests/Gossip.lua"))
gossipSuite({ test = test, equal = equal, core = core, client = client,
    serialize = serialize, roundtrip = roundtrip, tooltipText = tooltipText, A = A, B = B, TIME = TIME })
local interfaceSuite = assert(loadstring(sources["Tests/Conversation.lua"], "@Tests/Conversation.lua"))
local surfaces=interfaceSuite({ test = test, equal = equal, core = core, client = client, loadModule = loadModule,
    roundtrip = roundtrip, serialize = serialize })
local diagnosticsSuite = assert(loadstring(sources["Tests/Diagnostics.lua"], "@Tests/Diagnostics.lua"))
diagnosticsSuite({ test = test, equal = equal, core = core, client = client, serialize = serialize, roundtrip = roundtrip, loadModule = loadModule })
local parchmentSuite=assert(loadstring(sources["Tests/QuestPresentation.lua"],"@Tests/QuestPresentation.lua"))
local parchmentFixtures=parchmentSuite({test=test,equal=equal,core=core,client=client,loadModule=loadModule,serialize=serialize,surfaces=surfaces})
local configurationSuite=assert(loadstring(sources["Tests/Configuration.lua"],"@Tests/Configuration.lua"))
local configurationFixtures=configurationSuite({test=test,equal=equal,core=core,client=client,loadModule=loadModule,
    serialize=serialize,roundtrip=roundtrip,surfaces=surfaces,parchment=parchmentFixtures})
configurationFixtures.version=metadata.Version
local typographySuite=assert(loadstring(sources["Tests/Typography.lua"],"@Tests/Typography.lua"))
typographySuite({test=test,equal=equal,core=core,client=client,serialize=serialize,roundtrip=roundtrip,
    surfaces=surfaces,parchment=parchmentFixtures,configuration=configurationFixtures})
local piecesSuite=assert(loadstring(sources["Tests/Pieces.lua"],"@Tests/Pieces.lua"))
piecesSuite({test=test,equal=equal,core=core,client=client,serialize=serialize,roundtrip=roundtrip,
    surfaces=surfaces,configuration=configurationFixtures})
local windowSuite=assert(loadstring(sources["Tests/Window.lua"],"@Tests/Window.lua"))
windowSuite({test=test,equal=equal,core=core,configuration=configurationFixtures})
local cornersSuite=assert(loadstring(sources["Tests/Corners.lua"],"@Tests/Corners.lua"))
cornersSuite({test=test,equal=equal,core=core,configuration=configurationFixtures,loadModule=loadModule})
local chatScene=assert(loadstring(sources["Tests/Chat.lua"],"@Tests/Chat.lua"))({test=test,equal=equal,core=core,
    configuration=configurationFixtures,loadModule=loadModule,client=client,serialize=serialize})
assert(loadstring(sources["Tests/ChatSystem.lua"],"@Tests/ChatSystem.lua"))({test=test,equal=equal,core=core,percentile=percentile,
    configuration=configurationFixtures,serialize=serialize,chatScene=chatScene,loadModule=loadModule})
local statusSuite=assert(loadstring(sources["Tests/StatusBars.lua"],"@Tests/StatusBars.lua"))
statusSuite({test=test,equal=equal,configuration=configurationFixtures,loadModule=loadModule,serialize=serialize})
assert(loadstring(sources["Tests/ActionBars.lua"],"@Tests/ActionBars.lua"))({test=test,equal=equal,configuration=configurationFixtures,loadModule=loadModule})
local petFixtures=assert(loadstring(sources["Tests/PetBar.lua"],"@Tests/PetBar.lua"))({test=test,equal=equal,configuration=configurationFixtures,loadModule=loadModule})
assert(loadstring(sources["Tests/StanceBar.lua"],"@Tests/StanceBar.lua"))({test=test,equal=equal,pet=petFixtures,loadModule=loadModule})
local unitFixtures={test=test,equal=equal,configuration=configurationFixtures,loadModule=loadModule}
assert(loadstring(sources["Tests/PlayerFrame.lua"],"@Tests/PlayerFrame.lua"))(unitFixtures)
assert(loadstring(sources["Tests/TargetFrame.lua"],"@Tests/TargetFrame.lua"))(unitFixtures)
local notificationsSuite=assert(loadstring(sources["Tests/Notifications.lua"],"@Tests/Notifications.lua"))
notificationsSuite({test=test,equal=equal,core=core,configuration=configurationFixtures,loadModule=loadModule,serialize=serialize,
    cornersScene=configurationFixtures.cornersScene,client=client})
local minimapSuite=assert(loadstring(sources["Tests/MinimapFrame.lua"],"@Tests/MinimapFrame.lua"))
minimapSuite({test=test,equal=equal,core=core,configuration=configurationFixtures,loadModule=loadModule,serialize=serialize})
-- 0.27.0: itens da conta no cliente simulado (fotos, dica e janela), sobre a cena do minimapa.
local accountSuite=assert(loadstring(sources["Tests/AccountItems.lua"],"@Tests/AccountItems.lua"))
local accountFixtures={test=test,equal=equal,percentile=percentile,core=core,configuration=configurationFixtures,loadModule=loadModule,serialize=serialize}
accountSuite(accountFixtures)
local cinematicSuite=assert(loadstring(sources["Tests/Cinematic.lua"],"@Tests/Cinematic.lua"))
cinematicSuite({test=test,equal=equal,core=core,client=client,loadModule=loadModule,serialize=serialize,
    roundtrip=roundtrip,surfaces=surfaces,parchment=parchmentFixtures,configuration=configurationFixtures,A=A})
local finishingSuite=assert(loadstring(sources["Tests/Finishing.lua"],"@Tests/Finishing.lua"))
finishingSuite({test=test,equal=equal,core=core,client=client,loadModule=loadModule,serialize=serialize,
    surfaces=surfaces,parchment=parchmentFixtures,A=A})
local merchantSuite=assert(loadstring(sources["Tests/Merchant.lua"],"@Tests/Merchant.lua"))
local merchantFixtures=merchantSuite({test=test,equal=equal,core=core,client=client,loadModule=loadModule,serialize=serialize,
    roundtrip=roundtrip,surfaces=surfaces,A=A,TIME=TIME})
-- 0.27.0: inventário da conta e motor de filtros (Lua puro).
local inventoryFixtures={test=test,equal=equal,core=core,serialize=serialize}
local inventorySuite=assert(loadstring(sources["Tests/AccountInventory.lua"],"@Tests/AccountInventory.lua"))
inventorySuite(inventoryFixtures)
local economySuite=assert(loadstring(sources["Tests/Economy.lua"],"@Tests/Economy.lua"))
for _,name in ipairs({"Mounts","Achievements","QuestRegister","QuestStories"}) do
    local path="Tests/"..name..".lua"
    assert(loadstring(sources[path],"@"..path))({test=test,equal=equal,core=core,configuration=configurationFixtures,loadModule=loadModule})
end
economySuite({test=test,equal=equal,core=core,configuration=configurationFixtures,loadModule=loadModule})
-- 0.84.0: lugar, ordem e teclado de todas as janelas (ADR-020).
assert(loadstring(sources["Tests/Places.lua"],"@Tests/Places.lua"))({test=test,equal=equal,configuration=configurationFixtures,loadModule=loadModule,serialize=serialize,sources=sources})
-- 0.28.0: organização dos bancos (Lua puro e execução no cliente simulado).
local organizerSuite=assert(loadstring(sources["Tests/BankOrganizer.lua"],"@Tests/BankOrganizer.lua"))
local organizerFixtures={test=test,equal=equal,percentile=percentile,core=core,serialize=serialize,roundtrip=roundtrip,configuration=configurationFixtures,loadModule=loadModule}
organizerSuite(organizerFixtures)
local bagSuite=assert(loadstring(sources["Tests/Bag.lua"],"@Tests/Bag.lua"))
bagSuite({test=test,equal=equal,core=core,loadModule=loadModule,roundtrip=roundtrip,A=A,TIME=TIME})
local selfTestSuite=assert(loadstring(sources["Tests/SelfTest.lua"],"@Tests/SelfTest.lua"))
selfTestSuite({test=test,equal=equal,core=core,client=client,loadModule=loadModule,serialize=serialize,roundtrip=roundtrip,
    surfaces=surfaces,parchment=parchmentFixtures,merchant=merchantFixtures,metadata=metadata,chatScene=chatScene})
local sentinelSuite=assert(loadstring(sources["Tests/Sentinel.lua"],"@Tests/Sentinel.lua"))
local sentinelCost=sentinelSuite({test=test,equal=equal,core=core,client=client,loadModule=loadModule,roundtrip=roundtrip})
local geometrySuite=assert(loadstring(sources["Tests/Geometry.lua"],"@Tests/Geometry.lua"))
local geometry=geometrySuite({test=test,equal=equal,core=core,loadModule=loadModule,surfaces=surfaces,
    parchment=parchmentFixtures,merchant=merchantFixtures,configuration=configurationFixtures})
if _G.NERDWOW_FAILURES and #_G.NERDWOW_FAILURES>0 then error(#_G.NERDWOW_FAILURES.." falhas:\n"..table.concat(_G.NERDWOW_FAILURES,"\n----\n")) end
if only then
    assert(passed>0,"Filtro sem casos")
    return string.format("Filtro \"%s\": %d cenários aprovados.\n%s",only,passed,
        organizerFixtures.orgIdleBench or organizerFixtures.orgPrepBench or organizerFixtures.orgDepositBench or organizerFixtures.orgWindowBench
        or (accountFixtures.accountPerf and string.format("Aba Itens: rolagem %.2f ms por passo (%.1f KiB alocados); abrir %.1f ms.",
            accountFixtures.accountPerf.scrollMs,accountFixtures.accountAllocKB or 0,accountFixtures.accountPerf.openMs)) or "")
end
local report=string.format("%d cenários aprovados; runtime: %s / %s. Integração real no Retail pendente.\n%s",
    passed, _VERSION, jit and jit.version or "sem JIT", estimate.."\n"..geometry.."\n"..sentinelCost)
if accountFixtures.accountPerf then
    local p=accountFixtures.accountPerf
    report=report..string.format("\nAba Itens (Bolsas e profissões): %d itens abertos em %.1f ms; rolagem %.2f ms por passo da roda (menor mediana de 7 rodadas em %d de até 3 lotes, JIT e coletor parados como no critério de Medição-de-desempenho.md) e %.1f KiB alocados por passo no simulador (inclui as tabelas que o cliente simulado cria a cada SetPoint), com %d linhas no pool da lista virtual; busca composta %.1f ms (cliente simulado).",
        p.items,p.openMs,p.scrollMs,accountFixtures.accountScrollBatches or 1,accountFixtures.accountAllocKB or 0,p.frames,p.queryMs)
end
if organizerFixtures.orgBench then report=report.."\n"..organizerFixtures.orgBench end
if organizerFixtures.orgGuildBench then report=report.."\n"..organizerFixtures.orgGuildBench end
if organizerFixtures.orgWindowBench then report=report.."\n"..organizerFixtures.orgWindowBench end
if organizerFixtures.orgDepositBench then report=report.."\n"..organizerFixtures.orgDepositBench end
if organizerFixtures.orgPrepBench then report=report.."\n"..organizerFixtures.orgPrepBench end
if organizerFixtures.orgIdleBench then report=report.."\n"..organizerFixtures.orgIdleBench end
if inventoryFixtures.inventorySize then
    local z=inventoryFixtures.inventorySize
    report=report..string.format("\nInventário da conta: %d espaços (10 personagens com bolsas, 6 abas de banco e equipado; 5 abas do Bando de Guerra; guilda com 8 abas) = %.1f KiB serializados; %d posses lidas em %.1f ms (LuaJIT, fora do cliente).",
        z.slots,z.bytes/1024,z.holdings,z.decodeMs)
end
if configurationFixtures.storyBytes then
    report=report..string.format("\nHistórias (0.59.0): missões concluídas de 60 personagens (1000 sorteios com repetição entre 3000 missões acompanhadas, por personagem) = %.1f KiB no SavedVariables (%.0f bytes por personagem).",
        configurationFixtures.storyBytes/1024,configurationFixtures.storyBytes/60)
end
if previewFonts then
    local preview=assert(loadstring(sources["Tests/QuestPreview.lua"],"@Tests/QuestPreview.lua"))
    report=report.."\n<!--NERDWOW_PREVIEW-->\n"..preview(parchmentFixtures,previewFonts,configurationFixtures)
end
return report
