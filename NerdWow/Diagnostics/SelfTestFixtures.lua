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
