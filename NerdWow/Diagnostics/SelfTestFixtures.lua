local _, addon = ...
-- Dados de exemplo do autoteste no cliente. Lua puro: cada chamada devolve tabelas novas,
-- no mesmo formato dos modelos capturados, sem NPC, missão ou vendedor reais. Os nomes levam
-- "(exemplo)" para o jogador reconhecer a tela de teste. Textos longos de propósito, para
-- exercitar quebra, rolagem e caixas de largura fixa.
local Fixtures = {}
addon.SelfTestFixtures = Fixtures
local NPC = { name = "Estalajadeira Valéria Corvaprata (exemplo)", title = "Hospedagem e Mercadorias", faction = "Alliance" }
local PLACE = { zone = "Floresta de Elwynn", subZone = "Estalagem do Leão Orgulhoso", mapID = 37 }

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

function Fixtures.Gossip()
    return { moment = "GOSSIP", npc = copy(NPC), location = copy(PLACE),
        text = "Bem-vinda à minha estalagem, viajante cansada. A estrada de Ventobravo anda perigosa; "
            .. "sente-se perto da lareira e me conte o que procura.\n\nTemos quartos, pão quente e boatos frescos.",
        options = {
            { index = 1, optionID = 9001, text = "O que posso fazer numa estalagem?" },
            { index = 2, optionID = 9002, text = "Vincule sua pedra de regresso a esta estalagem." },
            { index = 3, optionID = 9003, text = "Quero ver o que você tem à venda." },
            { index = 4, optionID = 9004, text = "Conte-me os boatos sobre os kobolds das minas de Fargodeep e da Vila d'Ouro." },
        } }
end

local MOMENTS = { OFFER = true, PROGRESS = true, COMPLETE = true }
function Fixtures.Quest(moment)
    if not MOMENTS[moment] then return nil end
    return { moment = moment,
        quest = { id = 900001, title = "Os nomes nas margens do arquivo (exemplo)",
            description = "Áurea é a memória destes tomos. Centenas de nomes esperam por uma voz.\n\n"
                .. "Traga os tomos antes que a umidade termine o trabalho do fogo.",
            objectiveText = "Recupere os três tomos chamuscados e leia os nomes no memorial.",
            progressText = "Ainda sinto o cheiro da umidade. Encontrou os tomos?",
            rewardText = "Anaris. Telenor. Myriel Corvaprata… Ouviu? Estão de volta." },
        npc = { name = "Arquivista Velann (exemplo)", title = "Guardiã dos Tomos Queimados", faction = "Alliance" },
        location = { zone = "Lua-prata", subZone = "Corredor dos Arquivistas", mapID = 2393 },
        objectives = { { index = 1, text = "Tomos chamuscados", fulfilled = 2, required = 3, finished = false },
            { index = 2, text = "Leia os nomes no memorial", fulfilled = 1, required = 1, finished = true } },
        requiredItems = { { index = 1, itemID = 503, name = "Tomo chamuscado", icon = 133743, quantity = 3, quality = 1 } },
        rewards = { choices = { { index = 1, itemID = 501, name = "Tinteiro da Vigília", icon = 134937, quantity = 1, quality = 3 },
                { index = 2, itemID = 502, name = "Pena de Myriel", icon = 132926, quantity = 2, quality = 4 } },
            fixed = { { index = 1, itemID = 504, name = "Memórias do arquivo", icon = 134939, quantity = 3, quality = 2 } },
            money = 120040, experience = 550 } }
end

-- Estado que o QuestFrame forneceria; o autoteste não lê nem altera missões reais.
function Fixtures.QuestState(model)
    return { questID = model.quest.id, autoAccept = false, canComplete = model.moment == "PROGRESS",
        choiceCount = #model.rewards.choices }
end

function Fixtures.Merchant()
    return { npc = { name = "Brabo Trançamar (exemplo)", faction = "Alliance", source = "npc" },
        location = { mapID = 84, zone = "Ventobravo", subZone = "Os Canais" }, money = 1523780,
        items = {
            { index = 1, itemID = 4540, name = "Pão Rústico", icon = 133964, price = 25, stack = 5, available = -1,
                usable = true, purchasable = true, maxStack = 200, classID = 0, quality = 1 },
            { index = 2, itemID = 2901, name = "Picareta de Mineração", icon = 134708, price = 81, stack = 1, available = 3,
                usable = true, purchasable = true, maxStack = 1, classID = 7, quality = 1 },
            { index = 3, itemID = 12345, name = "Elmo de Placas Ávido do Guardião de Ventobravo", icon = 133071, price = 2000000,
                stack = 1, available = -1, usable = false, purchasable = true, maxStack = 1, classID = 4, quality = 3 },
            { index = 4, itemID = 6789, name = "Selo do Mercador", icon = 133784, price = 0, stack = 1, available = -1,
                usable = true, purchasable = true, maxStack = 20, classID = 15, extended = true,
                costs = { { currencyID = 2032, name = "Selo Comercial", icon = 4696085, amount = 2, owned = 3 } } },
            { index = 5, itemID = 777, name = "Lanterna Velha", icon = 134514, price = 100, stack = 1, available = 0,
                usable = true, purchasable = true, maxStack = 1, classID = 15 },
        },
        buyback = { { index = 1, itemID = 2589, name = "Linho", icon = 132889, price = 48, quantity = 4, usable = true } },
        canRepair = true, repairCost = 31240, guildRepair = true, durability = .64 }
end

-- 0.27.0: inventário da conta de exemplo (janela Itens da conta). Personagens, reino e guilda fictícios; itens com os
-- dados já resolvidos (o autoteste não depende do cache do cliente). seen: segundos atrás da última foto.
local INV_ICON = "Interface\\Icons\\"
function Fixtures.Inventory()
    local function item(id, name, quality, classID, subclassID, className, subclassName, expansion, icon, extra)
        local t = { itemID = id, name = name, quality = quality, classID = classID, subclassID = subclassID, className = className,
            subclassName = subclassName, expansion = expansion, icon = INV_ICON .. icon, bindType = 0, reqLevel = 0, reagent = classID == 7,
            -- 0.28.0: pilha máxima e nível básico, para a organização dos bancos.
            stack = (classID == 2 or classID == 4) and 1 or (classID == 0 and 20 or (classID == 9 and 1 or 200)), baseLevel = expansion == 10 and 70 or 5 }
        for key, value in pairs(extra or {}) do t[key] = value end
        return t
    end
    local info = {
        ["2589"] = item(2589, "Tecido de Linho", 1, 7, 5, "Material", "Tecido", 0, "INV_Fabric_Linen_01"),
        ["4306"] = item(4306, "Tecido de Seda", 1, 7, 5, "Material", "Tecido", 0, "INV_Fabric_Silk_01"),
        ["2592"] = item(2592, "Tecido de Lã", 1, 7, 5, "Material", "Tecido", 0, "INV_Fabric_Wool_01"),
        ["222730"] = item(222730, "Fio Ondulante (exemplo)", 2, 7, 5, "Material", "Tecido", 10, "INV_Fabric_Silk_02"),
        ["210796"] = item(210796, "Micoflor (exemplo)", 1, 7, 9, "Material", "Erva", 10, "INV_Misc_Herb_10"),
        ["210799"] = item(210799, "Lírio Abençoado (exemplo)", 2, 7, 9, "Material", "Erva", 10, "INV_Misc_Herb_11"),
        ["2770"] = item(2770, "Minério de Cobre", 1, 7, 7, "Material", "Metal e Pedra", 0, "INV_Ore_Copper_01"),
        ["2318"] = item(2318, "Couro Leve", 1, 7, 6, "Material", "Couro", 0, "INV_Misc_LeatherScrap_03"),
        ["212345::::::::80:::::2:10354"] = item(212345, "Elmo do Abismo Rúnico (exemplo)", 4, 4, 4, "Armadura", "Placa", 10, "INV_Helmet_03",
            { ilvl = 636, reqLevel = 80, bindType = 2 }),
        ["212346::::::::80"] = item(212346, "Botas do Andarilho (exemplo)", 3, 4, 2, "Armadura", "Couro", 10, "INV_Boots_05",
            { ilvl = 610, reqLevel = 80, bindType = 2 }),
        ["212347::::::::80"] = item(212347, "Cajado da Garra Selvagem (exemplo)", 4, 2, 10, "Arma", "Bastões", 10, "INV_Staff_08",
            { ilvl = 619, reqLevel = 80, bindType = 1 }),
        ["19019"] = item(19019, "Espada Lendária (exemplo)", 5, 2, 7, "Arma", "Espadas de Uma Mão", 0, "INV_Sword_39",
            { ilvl = 80, reqLevel = 60, bindType = 1 }),
        ["6948"] = item(6948, "Pedra de Regresso", 1, 15, 0, "Diversos", "Lixo", nil, "INV_Misc_Rune_01", { bindType = 1 }),
        ["118"] = item(118, "Poção de Cura Menor", 1, 0, 1, "Consumível", "Poção", 0, "INV_Potion_51"),
        ["67538"] = item(67538, "Receita: Ampola das Areias (exemplo)", 4, 9, 6, "Receita", "Alquimia", 3, "INV_Scroll_04"),
    }
    local guild = { key = "Guilda de Exemplo-Exemplo", name = "Guilda de Exemplo", realm = "Exemplo" }
    local chars = {
        { guid = "Player-0000-EXEMPLO1", name = "Thalyss", realm = "Exemplo", class = "PRIEST", level = 80, faction = "Alliance", guild = guild.key },
        { guid = "Player-0000-EXEMPLO2", name = "Lunaris", realm = "Exemplo", class = "DRUID", level = 80, faction = "Alliance", guild = guild.key },
        { guid = "Player-0000-EXEMPLO3", name = "Bronn", realm = "Exemplo", class = "WARRIOR", level = 72, faction = "Alliance" },
        { guid = "Player-0000-EXEMPLO4", name = "Seraphine", realm = "Exemplo", class = "MAGE", level = 80, faction = "Alliance" },
    }
    local tabs = {
        { owner = chars[1].guid, place = "bags", tab = 1, seen = 0, entries = { { item = "2589", count = 35 }, { item = "210796", count = 5 }, { item = "118", count = 12 } } },
        { owner = chars[1].guid, place = "bank", tab = 1, seen = 3 * 3600, entries = { { item = "210796", count = 40 }, { item = "212346::::::::80", count = 1 } } },
        { owner = chars[1].guid, place = "equip", tab = 1, seen = 0, entries = { { item = "212347::::::::80", count = 1, bound = true } } },
        { owner = chars[2].guid, place = "bags", tab = 1, seen = 2 * 86400, entries = { { item = "222730", count = 12 }, { item = "19019", count = 1, bound = true }, { item = "2318", count = 60 } } },
        { owner = chars[2].guid, place = "bags", tab = 2, seen = 2 * 86400, entries = { { item = "210799", count = 18 } } },
        { owner = chars[2].guid, place = "equip", tab = 1, seen = 2 * 86400, entries = { { item = "212345::::::::80:::::2:10354", count = 1, bound = true } } },
        { owner = chars[3].guid, place = "bank", tab = 2, seen = 6 * 86400, entries = { { item = "4306", count = 60 }, { item = "2592", count = 140 }, { item = "2770", count = 85 } } },
        { owner = chars[4].guid, place = "bags", tab = 1, seen = 3600, entries = { { item = "67538", count = 1 }, { item = "2589", count = 20 } } },
        { owner = "warband", place = "warband", tab = 2, seen = 2 * 3600, entries = { { item = "210796", count = 120 }, { item = "222730", count = 30 }, { item = "212346::::::::80", count = 1 } } },
        { owner = guild.key, place = "guild", tab = 3, seen = 5 * 3600, entries = { { item = "222730", count = 200 }, { item = "6948", count = 1 }, { item = "2592", count = 40 } } },
    }
    return { chars = chars, guild = guild, tabs = tabs, info = info }
end
-- 0.28.0: banco do Bando de Guerra de exemplo para a organização (abas Bolsas e Organizar): três abas de 98 espaços
-- bagunçadas e uma de Diversos. 0.31.0: cada aba com a lista ordenada de categorias (Herborismo e Alquimia; Tecidos;
-- Esfolamento e Mineração) e uma pedra sem categoria. Itens e nomes fictícios do inventário de exemplo; nada do banco real
-- é lido nem movido.
function Fixtures.Economy()
    local data = { at = 1800000000, current = "example-1", warband = 248500 * 10000, characters = {} }
    local day = addon.Economy.Day(data.at)
    local names = { "Thalyss (exemplo)", "Lunaris (exemplo)", "Bronn (exemplo)", "Mirela (exemplo)" }
    local classes = { "Sacerdote", "Druida", "Guerreiro", "Maga" }
    for i, name in ipairs(names) do
        local e = { gold = (300574 - i * 46250) * 10000, className = classes[i], race = "Elfo Noturno",
            itemLevel = 645.8 - i, goldDays = {}, played = { total = 3564000, level = 266400 },
            seen = data.at - (i - 1) * 15 * 86400, currencies = {}, reputations = {} }
        for j, amount in ipairs({ 250000, 247491, 248085, 249541, 253681, 252758, 254324 }) do
            e.goldDays[day - 7 + j] = (amount - (i - 1) * 46250) * 10000
        end
        for j, currency in ipairs({ "Pedras de Bravura", "Cristais de Ressonância", "Honra", "Conquista" }) do
            e.currencies[j] = { id = j, name = currency, quantity = 160 * i + 370 * j, limit = j < 3 and 0 or 15000,
                weekly = 0, weeklyLimit = 0, shared = false }
        end
        for j, faction in ipairs({ "Conselho de Dornogal", "As Profundezas Ressonantes", "As Arathi de Santificação" }) do
            e.reputations[j] = { id = j, name = faction, progress = 50 * i + 2500 - 180 * j,
                limit = 2500, level = 11 + i, label = "Renome " .. (11 + i), shared = j == 3 }
        end
        data.characters[i] = { guid = "example-" .. i, name = name, realm = "Reino de Exemplo", level = 80,
            faction = "Alliance", economy = e }
    end
    data.me = data.characters[1]
    return data
end

function Fixtures.OrganizeSample()
    local data = Fixtures.Inventory()
    local function tab(n, rule, items)
        local key = "warband:" .. (14 + n)
        local list = {}
        for slot, e in pairs(items) do list[slot] = { item = e[1], count = e[2] } end
        return { id = 14 + n, tab = n, key = key, label = "Aba " .. n, slots = 98, items = list, rule = rule }
    end
    local containers = {
        tab(1, { accept = { "her", "alq" }, dir = "asc" }, { [1] = { "210796", 50 }, [3] = { "118", 12 }, [5] = { "210799", 18 }, [8] = { "210796", 150 },
            [9] = { "2589", 20 }, [12] = { "67538", 1 }, [20] = { "210796", 30 } }),
        tab(2, { accept = { "alf" }, dir = "desc" }, { [1] = { "2592", 40 }, [2] = { "222730", 30 }, [4] = { "2589", 15 }, [7] = { "6948", 1 },
            [10] = { "4306", 60 }, [11] = { "210799", 2 } }),
        tab(3, { accept = { "esf" }, dir = "asc" }, { [2] = { "2318", 25 }, [6] = { "2770", 85 } }),
        -- 0.29.0: aba de Diversos do banco (só sobras): recebe a pedra sem categoria que sai da aba de Tecidos; a lã que está
        -- nela sai para a aba de Tecidos.
        tab(4, { misc = true, dir = "asc" }, { [1] = { "2592", 5 } }),
    }
    local rules = {}
    for _, c in ipairs(containers) do rules[#rules + 1] = { key = c.key, accept = c.rule.accept, misc = c.rule.misc, dir = c.rule.dir } end
    -- 0.31.0: a guilda de exemplo tem uma aba de Mineração (bancos compartilhados primeiro: o minério que está na aba de
    -- Esfolamento espera a guilda, com o motivo "espera a guilda (longo prazo)").
    rules[#rules + 1] = { key = "guild:" .. data.guild.key .. ":1", accept = { "min" }, dir = "asc" }
    -- 0.34.0: a guilda de exemplo em "Organizar tudo" (o minério espera a guilda) e 12 espaços livres nas bolsas para o
    -- "Separar nas bolsas" (nada é movido: Executar e Separar recusam a amostra).
    return { kind = "warband", containers = containers, rules = addon.BankOrganizer.CleanTabs(rules), info = data.info, guild = data.guild.key,
        guildModes = { [data.guild.key] = "tudo" }, freeBags = 12 }
end

-- Monta uma base em memória (AccountInventory) com o exemplo. now: hora do servidor para o "visto em".
function Fixtures.InventoryStore(now)
    local data = Fixtures.Inventory()
    local store = addon.AccountInventory.Open(nil)
    for _, c in ipairs(data.chars) do store.SetCharacter(c.guid, c, now) end
    store.SetGuild(data.guild.key, data.guild)
    for _, t in ipairs(data.tabs) do store.SetTab(t.owner, t.place, t.tab, t.entries, now - t.seen) end
    return store, data
end
