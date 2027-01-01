local _, addon = ...
-- Dados de exemplo do autoteste no cliente. Lua puro: cada chamada devolve tabelas novas,
-- no mesmo formato dos modelos capturados, sem NPC, missão ou vendedor reais. Os nomes levam
-- "(exemplo)" para o jogador reconhecer a tela de teste. Textos longos de propósito, para
-- exercitar quebra, rolagem e caixas de largura fixa.
local Fixtures = {}
addon.SelfTestFixtures = Fixtures
local NPC = { name = "Estalajadeira Valéria Corvaprata (exemplo)", title = "Hospedagem e Mercadorias", faction = "Alliance" }
local PLACE = { zone = "Floresta de Elwynn", subZone = "Estalagem do Leão Orgulhoso", mapID = 37 }

function Fixtures.Actions()
    local sample={}
    local icons={135812,135846,136048,132337,132222,136116,134414,134829,135940,132347,136243,135932}
    for n,offset in ipairs({0,12,60,48}) do
        for i=1,11 do
            sample[offset+i]={icon=icons[1+(i+n*3)%12],key=({"","A","S","C"})[n]..(i==11 and "-" or i%10),
                active=i==2,proc=i==3,mana=i==4,far=i==5,auto=i==6,count=i==7 and "2" or i==8 and "18" or "",
                seconds=i==9 and "7" or nil}
        end
    end
    return sample
end

-- Barra de mascote do mockup aprovado: seis comandos, quatro habilidades, duas em ação automática e o modo Defensivo.
function Fixtures.Pet()
    local list={{132152,"C1"},{132328,"C2"},{136106,"C3"},{132278,"C4"},{132184,"C5",auto=true},{136097,"C6",seconds="7"},
        {132270,"C7",auto=true},{524350,"C8"},{132110,"C9",active=true},{}}
    local sample={grid=true}
    for i,item in ipairs(list) do
        sample[i]={icon=item[1],key=item[2],auto=item.auto,active=item.active,seconds=item.seconds,far=i==4,unusable=i==8}
    end
    return sample
end

-- Barra de posturas do mockup aprovado: a primeira ativa, a penúltima em recarga e a última indisponível. pet diz se a
-- cena tem mascote.
function Fixtures.Stances(count,pet)
    local icons={132276,132115,132144,136036,132145,132128}
    local sample={pet=pet==true}
    for i=1,count do
        sample[i]={icon=icons[i],key="CF"..i,active=i==1,seconds=i==count-1 and "8" or nil,blocked=i==count and i>1}
    end
    return sample
end

-- Janela do jogador: os valores do mockup aprovado e os estados que mudam o desenho. Nada vem do personagem real.
function Fixtures.Player()
    local function sample(id,rows,name,class,token,health,power,extra)
        local s={id=id,rows=rows,name=name,class=class,token=token,level="80",portrait=132276,
            health={percent=health[1],text=health[2]},power={percent=power[1],text=power[2]}}
        for key,value in pairs(extra or {}) do s[key]=value end
        return s
    end
    return {
        sample("jogador_druida",3,"Lunaris","Druida","MANA",{94,"184,2 mil"},{78,"39 mil"},{points=3,max=5}),
        sample("jogador_uma_linha",1,"Lunaris","Druida","MANA",{94,"184,2 mil"},{78,"39 mil"},{points=3,max=5}),
        sample("jogador_ladino",2,"Umbrarrisa","Ladino","ENERGY",{41,"88,7 mil"},{100,"120"},{points=7,max=7}),
        sample("ladino_carregados_5",1,"Lunaris","Ladino","ENERGY",{94,"184,2 mil"},{61,"61"},
            {points=3,max=5,charged={[2]=true,[4]=true}}),
        sample("ladino_carregados_6",2,"Lunaris","Ladino","ENERGY",{94,"184,2 mil"},{61,"61"},
            {points=3,max=6,charged={[2]=true,[4]=true}}),
        sample("ladino_carregados_7",3,"Lunaris","Ladino","ENERGY",{94,"184,2 mil"},{61,"61"},
            {points=3,max=7,charged={[2]=true,[4]=true}}),
        sample("jogador_morto",3,"Brisalva","Caçador de Demônios","FURY",{0,"0"},{0,"0"},{dead=true}),
    }
end

function Fixtures.BarText()
    return {
        {id="texto_barras_curto_pontas",format="pct",numbers="short",position="sides"},
        {id="texto_barras_curto_meio",format="pct",numbers="short",position="center"},
        {id="texto_barras_longo_pontas",format="cur-max-pct",numbers="long",position="sides"},
        {id="texto_barras_longo_meio",format="cur-max-pct",numbers="long",position="center"},
    }
end

function Fixtures.Target()
    local icons={132276,136139,136081,135987}
    local effects={{icon=icons[1],text="12 s",debuff=true},{icon=icons[2],text="8 s",debuff=true},{icon=icons[3],text="1 m"},{icon=icons[4],text=""}}
    local function sample(id,rows,name,tag,level,mode,token,health,power,extra)
        local s={id=id,rows=rows,name=name,tag=tag,level=level,mode=mode,token=token,portrait=132276,
            health={percent=health[1],text=health[2]},power={percent=power[1],text=power[2]}}
        for key,value in pairs(extra or {}) do s[key]=value end
        return s
    end
    return {
        sample("alvo_hostil",3,"Arcturis","Fera · Raro elite","81","hostile","ENERGY",{62,"2,4 mi"},{55,"55"},{auras=effects,mark=8,pair=true,rank="rareelite",kind="Beast"}),
        sample("alvo_uma_linha",1,"Lunaris","Druida","80","friendly","MANA",{94,"184,2 mil"},{78,"39 mil"},{auras={effects[3]},kind="Humanoid",pvp="Alliance"}),
        sample("alvo_morto",2,"Ossário errante","Morto-vivo · Chefe","??","dead","MANA",{0,"0"},{0,"0"},{quest=true,rank="worldboss",kind="Undead"}),
        -- Sem retrato do jogo, com a silhueta do tipo.
        sample("alvo_estandarte",3,"Carrasco vil","Demônio · Elite","81","hostile","ENERGY",{62,"2,4 mi"},{55,"55"},
            {auras=effects,rank="elite",kind="Demon",pvp="Horde",hot=true,portrait=false}),
        sample("alvo_raro",2,"Viajante","Humanoide · Raro","80","hostile","MANA",{62,"2,4 mi"},{55,"55"},
            {rank="rare",kind="Humanoid",pvp="FFA",hot=true}),
        sample("alvo_humanoide_silhueta",2,"Viajante","Humanoide · Elite","81","hostile","ENERGY",{62,"2,4 mi"},{55,"55"},
            {auras=effects,rank="elite",kind="Humanoid",pvp="Horde",hot=true,portrait=false}),
        {id="alvo_vazio",rows=3,empty=true},
    }
end

function Fixtures.StatusBars()
    local S=addon.StatusBars
    local xp=S.Experience(18420,32800,42)
    local rested=S.Experience(18420,32800,42,8400,1,"Descansado",2)
    local level=S.Experience(1930,34200,43)
    local standard=S.Reputation({id=1090,name="Kirin Tor",kind="standing",reaction=6,rank=6,value=4600,max=12000,
        icon="Interface\\Icons\\Achievement_Reputation_KirinTor"})
    local renown=S.Reputation({id=2590,name="Conselho de Dornogal",kind="renown",blue=true,rank=14,value=1710,max=2500,
        icon="Interface\\Icons\\UI_MajorFaction_Storm"})
    local paragon=S.Reputation({id=2590,name=renown.name,kind="paragon",blue=true,rank=25,value=10000,max=10000,
        account=true,reward=true,icon=renown.icon})
    local account=S.Reputation({id=2590,name=renown.name,kind="renown",blue=true,rank=14,value=1710,max=2500,
        account=true,icon=renown.icon})
    return {
        {id="status_exp",xp=xp},
        {id="status_exp_descanso",xp=rested},
        {id="status_exp_ganho",xp=xp,gain={from=.42,to=xp.value/xp.max,elapsed=.35}},
        {id="status_exp_nivel",xp=level,gain={from=0,to=level.value/level.max,elapsed=.3,flash=true},
            notice={label="Nível 43"}},
        {id="status_rep_posicao",rep=standard},
        {id="status_rep_renome",rep=renown},
        {id="status_rep_paragao",rep=paragon},
        {id="status_rep_bando",rep=account},
        {id="status_cantos_exp",xp=xp,dock=true},
        {id="status_cantos_rep",rep=standard,dock=true},
        {id="status_cantos_duas",xp=rested,rep=account,dock=true},
        {id="status_cantos_sem",dock=true},
    }
end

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
    local data={at=1796572800,current="example-1",warband=3500*10000,characters={},count=6,complete=true,maxLevel=80}
    local characters={
        {"Lunaris","DRUID","Druida","Elfa Noturna","Equilíbrio","Azralon",80,639,239104512,0,"Luaprata"},
        {"Thalyss","HUNTER","Caçador","Worgen","Domínio das Feras","Azralon",80,632,412801280,2,"Luaprata"},
        {"Seraphine","PRIEST","Sacerdotisa","Draenei","Sagrado","Azralon",80,618,84550300,5,"Ventobravo"},
        {"Kaelthar","DEATHKNIGHT","Cavaleiro da Morte","Humano","Sangue","Nemesis",80,611,123007704,9,"Dornogal"},
        {"Mirabel","MAGE","Maga","Gnoma","Arcano","Azralon",72,540,6401800,14,"Valdrakken"},
        {"Brontus","WARRIOR","Guerreiro","Anão","Armas","Gallywix",65,402,955005,31,"Forjaz"}}
    local currencies={
        {1792,"Honra","achievement_legionpvptier4",8420,15000},
        {1602,"Dominação","achievement_legionpvp2tier3",1350,1600},
        {3008,"Pedras da Bravura","inv_valorstone_base",1460,2000},
        {2815,"Cristais de Ressonância","spell_azerite_essence14",12840,0},
        {2032,"Créditos do Comerciante","tradingpostcurrency",1100,0},
        {1166,"Insígnia Transtemporal","pvecurrency-justice",2275,0}}
    local day=addon.Economy.Day(data.at)
    data.total=data.warband
    local classColors={"ff7c0a","aad372","ffffff","c41e3a","3fc7eb","c69b6d"}
    for i,char in ipairs(characters) do
        local e={gold=char[9],className=char[3],race=char[4],itemLevel=char[8],goldDays={},currencies={},reputations={},
            visited=data.at-char[10]*86400,played={total=3564000,level=266400},
            profile={spec=char[5],zone=char[11]}}
        for j,c in ipairs(currencies) do
            e.currencies[c[1]]={id=c[1],name=c[2],icon=INV_ICON..c[3],quantity=math.floor(c[4]/i),
                limit=c[5],weekly=0,weeklyLimit=0,order=j,shared=j==5}
        end
        for j,rep in ipairs({{"A Tecelã","Colega",76,"friendship","ui_majorfactions_web"},{"Ventobravo","Reverenciado",73},
            {"Assembleia das Profundezas","Renome 21",69,"renown","ui_majorfactions_candle"}}) do
            e.reputations[j]={id=j,name=rep[1],progress=rep[3]-(i-1)*4,limit=100,level=j==3 and 21 or 6,
                label=rep[2],shared=j==3,kind=rep[4],icon=rep[5] and INV_ICON..rep[5]}
        end
        data.characters[i]={guid="example-"..i,name=char[1],class=char[2],classColor=classColors[i],realm=char[6],
            level=char[7],economy=e}
        data.total=data.total+e.gold
    end
    data.me=data.characters[1]
    data.me.guild="Nerdistórias"
    data.me.economy.profile.title="Embaixatriz "
    data.loginGold=data.me.economy.gold-1284*10000
    for i,gold in ipairs({19850,20410,20120,21730,22340,22626,23910}) do
        data.me.economy.goldDays[day-7+i]=i==7 and data.me.economy.gold or gold*10000
    end
    return data
end

function Fixtures.OrganizeSample()
    local data = Fixtures.Inventory()
    local function tab(n, rule, items)
        local key = "warband:" .. (14 + n)
        local list = {}
        for slot, e in pairs(items) do list[slot] = { item = e[1], count = e[2] } end
        return { id = 14 + n, tab = n, key = key, label = "Aba " .. n, bank="warband", slots = 98, items = list, rule = rule }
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
    containers[#containers+1]={id=6,tab=1,bank="bank",key="bank:"..data.chars[1].guid..":6",label="Equipamento",
        slots=98,items={},rule={accept={"equip"}}}
    containers[#containers+1]={id=1,tab=1,bank="guild",guild=true,key="guild:"..data.guild.key..":1",label="Mineração",
        slots=98,items={[1]={item="2770",count=17}},rule={accept={"min"}}}
    local rules = {}
    for _, c in ipairs(containers) do rules[#rules + 1] = { key = c.key, accept = c.rule.accept, misc = c.rule.misc, dir = c.rule.dir } end
    -- 0.31.0: a guilda de exemplo tem uma aba de Mineração (bancos compartilhados primeiro: o minério que está na aba de
    -- Esfolamento espera a guilda, com o motivo "espera a guilda (longo prazo)").
    -- 0.34.0: a guilda de exemplo em "Organizar tudo" (o minério espera a guilda) e 12 espaços livres nas bolsas para o
    -- "Separar nas bolsas" (nada é movido: Executar e Separar recusam a amostra).
    return { kind = "warband", containers = containers, rules = addon.BankOrganizer.CleanTabs(rules), info = data.info, guild = data.guild.key,
        guildModes = { [data.guild.key] = "tudo" }, freeBags = 12 }
end

function Fixtures.OrganizerSteel()
    return {kind="warband",containers={
        {key="warband:15",id=15,tab=1,label="Ferraria",slots=2,items={[1]={item="3859",count=2}}},
        {key="warband:16",id=16,tab=2,label="Mineração",slots=2,items={[1]={item="3859",count=18}}},
        {key="warband:17",id=17,tab=3,label="Diversos",slots=2,items={}}
    },rules={{key="warband:15",accept={"fer"}},{key="warband:16",accept={"min"}},{key="warband:17",misc=true}},
        info={["3859"]={itemID=3859,name="Barra de aço",classID=7,subclassID=7,quality=1,stack=20},
            ["2770"]={itemID=2770,name="Minério de Cobre",classID=7,subclassID=7,quality=1,stack=20},
            ["2771"]={itemID=2771,name="Minério de Estanho",classID=7,subclassID=7,quality=1,stack=20}}}
end

function Fixtures.OrganizerPages(full)
    local sample={kind="warband",drawingItems=true,containers={
        {key="warband:15",id=15,tab=1,label="Mineração antiga",slots=98,items={}},
        {key="warband:16",id=16,tab=2,label="Mineração nova",slots=98,items={}},
        {key="warband:17",id=17,tab=3,label="Ferraria",slots=98,items={[1]={item="3575",count=1}}},
        {key="warband:18",id=18,tab=4,label="Diversos",slots=98,items={}}
    },rules={{key="warband:15",accept={"min"}},{key="warband:16",accept={"min"}},
        {key="warband:17",accept={"fer"}},{key="warband:18",misc=true}},
        info={["3575"]={itemID=3575,name="Barra de ferro",classID=7,subclassID=7,expansion=0,stack=20}},
        model={edits={min={plus={}}}}}
    -- Um desenho antigo com um item muito além da última página, apesar de haver espaço na primeira.
    for i=1,(full and 98 or 2) do
        local id=919000+i; local key=tostring(id)
        sample.info[key]={itemID=id,name="Minério de exemplo "..i,classID=7,subclassID=7,expansion=0,stack=20}
        sample.model.edits.min.plus[i]=id
        sample.containers[1].items[i]={item=key,count=20}
    end
    if full then sample.rules[2].accept={"her"}
    else
        sample.order={min={919001}}
        for i=2,249 do sample.order.min[i]=0 end
        sample.order.min[250]=919002
    end
    sample.model=addon.BankOrganizer.CleanModel(sample.model)
    return sample
end

-- 0.57.0: categoria personalizada nova sem aba ligada (Integration/BankOrganizerWindow.lua, W.SampleNewCategory). A aba
-- "Aba livre" não aceita nada até o teste ligá-la à categoria criada; Minério de Cobre e Barra de ferro estão no banco,
-- os outros itens só existem no cache fictício (postos por ID, link, Shift+clique e busca sem acento).
function Fixtures.OrganizerNewCategory()
    -- 0.59.0: caminho completo do ícone (só o nome do arquivo não desenha: o print da 0.58.0 tinha as casas vazias).
    local function item(id,name,icon) return {itemID=id,name=name,classID=7,subclassID=7,expansion=0,stack=20,quality=1,icon=INV_ICON..icon} end
    local sample={kind="warband",drawingItems=true,containers={
        {key="warband:15",id=15,tab=1,label="Mineração",slots=98,items={[1]={item="2770",count=20}}},
        {key="warband:16",id=16,tab=2,label="Ferraria",slots=98,items={[1]={item="3575",count=1}}},
        {key="warband:17",id=17,tab=3,label="Aba livre",slots=98,items={}},
        {key="warband:18",id=18,tab=4,label="Diversos",slots=98,items={}}
    },rules={{key="warband:15",accept={"min"}},{key="warband:16",accept={"fer"}},{key="warband:17",accept={}},{key="warband:18",misc=true}},
        info={["2770"]=item(2770,"Minério de Cobre","INV_Ore_Copper_01"),["2771"]=item(2771,"Minério de Estanho","INV_Ore_Tin_01"),
            ["3575"]=item(3575,"Barra de ferro","INV_Ingot_Iron"),["3859"]=item(3859,"Barra de aço","INV_Ingot_Steel"),
            ["2838"]=item(2838,"Pedra Pesada","INV_Stone_09"),["2863"]=item(2863,"Pedra de Afiação Grosseira","INV_Stone_SharpeningStone_02")}}
    sample.model=addon.BankOrganizer.CleanModel({})
    return sample
end

function Fixtures.OrganizeMapSample()
    local sample=Fixtures.OrganizeSample()
    local cat=addon.BankOrganizer
    local slots={
        {"bank",6,1,"Coleta",{"her","esf"},"Ervas e Couros",{"210796","2318"}},
        {"bank",7,2,"Pessoal",{"equip"},"Pessoal",{}},
        {"bank",8,3,"Diversos",nil,nil,{"6948"}},
        {"warband",15,1,"Mineração",{"min"},nil,{"2770","210796"}},
        {"warband",16,2,"Ferraria",{"fer"},nil,{}},
        {"warband",17,3,"Tecidos",{"alf"},nil,{"2589","4306"}},
        {"warband",18,4,"Consumíveis",{"alq","comida"},"Poções e Comida",{"118"}},
        {"warband",19,5,"Diversos",nil,nil,{"6948"}},
        {"guild",1,1,"Forjar",{"min","fer"},"Forjar",{"2770"}},
        {"guild",2,2,"Alquimia",{"her","alq"},"Ervas e Poções",{"210796","118"}},
        {"guild",3,3,"Encantos e gemas",{"enc","joa"},"Encantos e Gemas",{}},
        {"guild",4,4,"Diversos",nil,nil,{"6948"}},
    }
    local bankKey=sample.containers[5].key:match("^bank:(.-):6$")
    sample.containers,sample.rules={},{}
    for _,spec in ipairs(slots) do
        local kind,id,tab,name,accept,wanted,itemIDs=spec[1],spec[2],spec[3],spec[4],spec[5],spec[6],spec[7]
        local key=kind=="warband" and ("warband:"..id) or kind..":"..(kind=="guild" and sample.guild or bankKey)..":"..id
        local items={}
        for index,itemID in ipairs(itemIDs) do items[index]={item=itemID,count=1} end
        local chosen=kind=="bank" and tab==1 and "INV_Pick_02" or nil
        sample.containers[#sample.containers+1]={key=key,id=id,tab=tab,bank=kind,guild=kind=="guild",label=name,icon=134400,slots=98,items=items}
        sample.rules[#sample.rules+1]={key=key,accept=accept,misc=not accept,name=wanted and "pers" or "rec",pName=wanted,pIcon=chosen}
    end
    sample.rules=cat.CleanTabs(sample.rules)
    return sample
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

-- 0.53.0: janela Bolsas e profissões (Integration/BagsWindow.lua UseFixture) na composição do mockup (Identidade/
-- tela-1-jogo.html, section.chars.bags: Lunaris é o personagem atual, com a mochila de 20, duas bolsas de 22, uma de 20 e
-- um espaço de bolsa vazio). Itens e nomes fictícios; as casas são de consulta (nenhum botão seguro, nenhum item real é
-- usado, movido ou vendido). Os outros personagens, o banco e o Bando de Guerra vêm do inventário de exemplo.
function Fixtures.Bags()
    local base = Fixtures.Inventory()
    local info = base.info
    local function item(key, id, name, quality, classID, subclassID, className, subclassName, expansion, icon, extra)
        local t = { itemID = id, name = name, quality = quality, classID = classID, subclassID = subclassID, className = className,
            subclassName = subclassName, expansion = expansion, icon = INV_ICON .. icon, bindType = 0, reqLevel = 0, reagent = classID == 7 }
        for k, v in pairs(extra or {}) do t[k] = v end
        info[key] = t
        return t
    end
    item("65893", 65893, "Essência de Areia (exemplo)", 1, 7, 9, "Material", "Erva", 3, "INV_Misc_Herb_Whiptail")
    item("58480", 58480, "Fragmento Volátil (exemplo)", 1, 7, 10, "Material", "Elemental", 3, "INV_Misc_Volatilefire")
    item("58087", 58087, "Pó Hipnótico (exemplo)", 2, 7, 12, "Material", "Encantamento", 3, "INV_Enchant_DustHypnotic")
    item("152510", 152510, "Âmbar Acordado (exemplo)", 2, 3, 6, "Gema", "Simples", 7, "INV_Misc_Gem_01")
    item("224572", 224572, "Ração do Andarilho (exemplo)", 1, 0, 5, "Consumível", "Comida e bebida", 10, "INV_Misc_Food_15")
    item("191383", 191383, "Frasco Elemental (exemplo)", 3, 0, 3, "Consumível", "Frasco", 9, "INV_Potion_51")
    item("228001", 228001, "Peitoral Bordado (exemplo)", 3, 4, 1, "Armadura", "Tecido", 10, "INV_Chest_Cloth_17",
        { ilvl = 610, reqLevel = 80, bindType = 2, appearance = "faltando" })
    item("228002", 228002, "Anel do Crepúsculo (exemplo)", 4, 4, 0, "Armadura", "Diversos", 10, "INV_Jewelry_Ring_15",
        { ilvl = 626, reqLevel = 80, bindType = 1 })
    item("44235", 44235, "Rédeas do Mamute (exemplo)", 4, 15, 5, "Diversos", "Montaria", 2, "Ability_Mount_Mammoth_Black", { bindType = 1 })
    item("8494", 8494, "Papagaio de Estimação (exemplo)", 3, 15, 2, "Diversos", "Mascote", 0, "INV_Pet_Parrot", { bindType = 1 })
    item("238001", 238001, "Carta Selada (exemplo)", 1, 12, 0, "Missão", "Missão", 11, "INV_Letter_15", { bindType = 4 })
    item("3300", 3300, "Pata de Coelho (exemplo)", 0, 15, 0, "Diversos", "Lixo", 0, "INV_Misc_Foot_Rabbit")
    item("4865", 4865, "Garra Rachada (exemplo)", 0, 15, 0, "Diversos", "Lixo", 0, "INV_Misc_Bone_01")
    local SELL = { ["3300"] = 25, ["4865"] = 1240, ["65893"] = 400, ["58480"] = 1500, ["224572"] = 2500, ["228001"] = 184000 }
    -- Mochila e bolsas equipadas; cells = { slot, item, quantidade, extra }.
    local bags = {
        { id = 0, title = "Mochila", icon = "INV_Misc_Bag_08", size = 20, cells = {
            { 1, "224572", 20 }, { 2, "191383", 3 }, { 3, "6948", 1 }, { 5, "212347::::::::80", 1, { level = 619 } },
            { 6, "228001", 1, { level = 610, isNew = true } }, { 7, "228002", 1, { level = 626 } }, { 9, "44235", 1 },
            { 10, "8494", 1 }, { 12, "238001", 1 }, { 13, "3300", 3 }, { 14, "4865", 2 }, { 17, "118", 12 } } },
        { id = 1, title = "Bolsa de Seda de Brasa (exemplo)", icon = "INV_Misc_Bag_EmbersilkBag", quality = 1, size = 22, cells = {
            { 1, "65893", 5 }, { 2, "58480", 12 }, { 3, "58087", 3 }, { 4, "67538", 1 }, { 6, "152510", 4 },
            { 7, "210796", 40 }, { 8, "210799", 18 }, { 10, "2589", 35 }, { 11, "4306", 20 } } },
        { id = 2, title = "Bolsa de Seda de Brasa (exemplo)", icon = "INV_Misc_Bag_EmbersilkBag", quality = 1, size = 22, cells = {
            { 1, "2770", 85 }, { 2, "2318", 60 }, { 4, "222730", 12 }, { 5, "2592", 140 } } },
        { id = 3, title = "Bolsa de Olhogelo (exemplo)", icon = "INV_Misc_Bag_26", quality = 1, size = 20, cells = {
            { 1, "212346::::::::80", 1, { level = 610 } } } },
    }
    local live, holdings = {}, {}
    local chars = { base.chars[2], base.chars[1], base.chars[4], base.chars[3] }
    local me = chars[1]
    for _, b in ipairs(bags) do
        local block = { key = "bag:" .. b.id, title = b.title, icon = INV_ICON .. b.icon, quality = b.quality, size = b.size, bag = b.id, cells = {} }
        for _, c in ipairs(b.cells) do
            local data = info[c[2]]
            local entry = { item = data, count = c[3], junk = data.quality == 0, value = (SELL[c[2]] or 0) * c[3] }
            for k, v in pairs(c[4] or {}) do entry[k] = v end
            block.cells[c[1]] = entry
            holdings[#holdings + 1] = { owner = me.guid, kind = "char", place = "bags", tab = 1, item = c[2], count = c[3] }
        end
        live[#live + 1] = block
    end
    -- As fotos dos outros lugares (o mesmo formato de AccountInventory Store.Each); as bolsas de Lunaris são as de cima.
    for _, t in ipairs(base.tabs) do
        if not (t.owner == me.guid and t.place == "bags") then
            local kind = t.owner == "warband" and "warband" or t.place == "guild" and "guild" or "char"
            for _, e in ipairs(t.entries) do
                holdings[#holdings + 1] = { owner = t.owner, kind = kind, place = t.place, tab = t.tab, item = e.item, count = e.count, bound = e.bound }
            end
        end
    end
    local tooltips = {
        [228001] = { "Vincula ao equipar", "Peito", "Tecido", "Nível de item 610", "+2.310 de Intelecto", "+4.128 de Vigor",
            "Requer nível 80", "Preço de venda: 18 po 40 pp" },
    }
    return { me = me, chars = chars, info = info, tabs = holdings, live = live, guildName = base.guild.name, tracked = { [210796] = true, [2770] = true },
        tooltips = tooltips, merchant = false }
end

-- Profissões fictícias da Tela 1, isoladas das capturas já aprovadas das bolsas.
function Fixtures.ProfessionOverview(kind)
    local complete={guid="sample-1",name="Ágata",realm="Reino de exemplo",class="MAGE",professionRead=true,professionAt=1798320000,groups={
        [171]={base=171,kind=1,rank=100,max=100,icon=136240,recipes="101,-102"},
        [2871]={base=171,kind=1,rank=42,max=100,icon=136240,recipes="101,103"},
        [185]={base=185,kind=3,rank=12,max=100,icon=133971},
    }}
    local empty={guid="sample-2",name="Jade",class="DRUID",professionRead=true,groups={}}
    local legacy={guid="sample-3",name="Âmbar",class="HUNTER",groups={}}
    local list={complete,empty,legacy}
    if kind=="muitos" then
        for i=4,30 do list[#list+1]={guid="sample-"..i,name="Personagem "..i,class="MAGE",groups={}} end
    end
    return addon.Professions.Overview({characters=list},
        kind=="sem_principal" and empty.guid or kind=="sem_registro" and legacy.guid or complete.guid,
        function(id) return {name=id==185 and "Culinária" or "Alquimia",expansion=id==2871 and "Expansão de exemplo" or nil} end)
end

function Fixtures.ProfessionBags()
    local P=addon.Professions
    local data=Fixtures.Bags()
    data.chars={}; data.tabs={}; data.skillNames={}; data.recipeNames={}; data.professionDetails={}
    data.professions={characters=data.chars,cache={}}
    local byName={}
    for i,c in ipairs({{"Lunaris","DRUID"},{"Thalyss","HUNTER"},{"Seraphine","PRIEST"},{"Kaelthar","DEATHKNIGHT"},{"Mirabel","MAGE"},{"Brontus","WARRIOR"}}) do
        local char={guid="Player-0000-PROF"..i,name=c[1],class=c[2],realm="Exemplo",groups={}}
        byName[c[1]]=char; data.chars[#data.chars+1]=char
    end
    data.me=data.chars[1]
    local prof={alq={171,"Alquimia",1},fer={164,"Ferraria",1},cou={165,"Couraria",1},alf={197,"Alfaiataria",1},
        enc={333,"Encantamento",1},eng={202,"Engenharia",1},her={182,"Herborismo",2},min={186,"Mineração",2},
        esf={393,"Esfolamento",2},joa={755,"Joalheria",1},cul={185,"Culinária",3},pes={356,"Pesca",3}}
    local art={alq="Trade_Alchemy",fer="Trade_Blacksmithing",cou="Trade_Leatherworking",alf="Trade_Tailoring",enc="Trade_Engraving",
        eng="Trade_Engineering",her="Trade_Herbalism",min="Trade_Mining",esf="INV_Misc_Pelt_Wolf_01",joa="INV_Misc_Gem_01",cul="INV_Misc_Food_15",pes="Trade_Fishing"}
    local function group(name,key,exp,rank,max)
        local def=prof[key]
        local id=def[1]+(exp=="Clássica" and 0 or exp=="Cataclysm" and 10000 or 20000)
        local c=byName[name]
        c.groups[id]={base=def[1],rank=rank,max=max,kind=def[3],icon=INV_ICON..art[key],recipes=""}
        data.skillNames[id]={name=def[2],expansion=exp}
        return c.groups[id]
    end
    for _,g in ipairs({{"Lunaris","alq","Clássica",300,300},{"Lunaris","alq","Cataclysm",75,75},{"Lunaris","alq","Khaz Algar",92,100},
        {"Lunaris","her","Khaz Algar",100,100},{"Lunaris","cul","Khaz Algar",64,100},{"Thalyss","cou","Clássica",300,300},
        {"Thalyss","cou","Khaz Algar",81,100},{"Thalyss","esf","Khaz Algar",100,100},{"Thalyss","pes","Khaz Algar",37,100},
        {"Seraphine","alf","Clássica",300,300},{"Seraphine","enc","Clássica",300,300},{"Kaelthar","fer","Clássica",300,300},
        {"Kaelthar","min","Clássica",300,300},{"Mirabel","eng","Clássica",300,300},{"Mirabel","alf","Clássica",300,300},
        {"Brontus","min","Clássica",300,300},{"Brontus","joa","Clássica",165,300}}) do group(g[1],g[2],g[3],g[4],g[5]) end
    local equipment={[12784]=true,[12796]=true,[12798]=true,[14152]=true,[14154]=true,[15062]=true,[15085]=true,[16007]=true}
    for _,item in ipairs({
        {2325,"Pigmento Preto",1,"inv_potion_63"},
        {3300,"Pata de Coelho",0,"inv_gauntlets_02"},
        {4865,"Pelagem Arruinada",0,"inv_misc_pelt_wolf_ruin_04"},
        {5134,"Pequena Pata Peluda",0,"ability_hunter_mendpet"},
        {6948,"Pedra de Regresso",1,"inv_misc_rune_01"},
        {7076,"Essência da Terra",2,"spell_nature_strengthofearthtotem02"},
        {7078,"Essência do Fogo",2,"spell_fire_volcano"},
        {7080,"Essência da Água",2,"spell_nature_acid_01"},
        {7082,"Essência do Ar",2,"spell_nature_earthbind"},
        {8150,"Sal Rochafunda",1,"inv_misc_dust_02"},
        {8170,"Couro Rústico",1,"inv_misc_leatherscrap_02"},
        {8171,"Pelego Rústico",1,"inv_misc_pelt_bear_ruin_02"},
        {9210,"Pigmento Fantasma",1,"inv_poison_mindnumbing"},
        {12359,"Barra de Tório",1,"inv_ingot_07"},
        {12360,"Barra de Arcanita",2,"inv_misc_stonetablet_05"},
        {12363,"Cristal Arcano",2,"inv_misc_gem_topaz_01"},
        {12364,"Esmeralda Enorme",2,"inv_misc_gem_emerald_01"},
        {12644,"Pedra de Amolar Densa",1,"inv_stone_grindingstone_05"},
        {12784,"Retalhador de Arcanita",3,"inv_axe_09"},
        {12796,"Martelo dos Titãs",3,"inv_hammer_09"},
        {12798,"Aniquilador",3,"inv_axe_12"},
        {12800,"Diamante Azerotiano",2,"inv_misc_gem_diamond_01"},
        {12808,"Essência de Morte-viva",2,"spell_shadow_shadetruesight"},
        {12809,"Pedra Guardiã",2,"inv_stone_02"},
        {12810,"Couro Encantado",1,"inv_misc_rune_05"},
        {12811,"Orbe da Retidão",2,"inv_misc_gem_pearl_03"},
        {13926,"Pérola Dourada",2,"inv_misc_gem_pearl_04"},
        {14046,"Bolsa de Runatrama",1,"inv_misc_bag_19"},
        {14047,"Runatrama",1,"inv_fabric_purplefire_01"},
        {14048,"Peça de Runatrama",1,"inv_fabric_purplefire_02"},
        {14152,"Veste do Arquimago",4,"inv_chest_cloth_38"},
        {14154,"Vestimenta da Fé Verdadeira",4,"inv_chest_cloth_31"},
        {14256,"Tecido Vil",1,"inv_fabric_felrag"},
        {14341,"Fio Rúnico",1,"spell_shadow_antimagicshell"},
        {14342,"Lunatrama",1,"inv_fabric_moonrag_01"},
        {15062,"Perneiras de Demossauro",3,"inv_pants_wolf"},
        {15085,"Armadura de Couro Maléfico",2,"inv_chest_plate06"},
        {15407,"Pelego Rústico Curado",1,"inv_misc_pelt_bear_03"},
        {15417,"Couro de Demossauro",1,"inv_misc_pelt_03"},
        {16000,"Tubo de Tório",1,"inv_gizmo_pipe_04"},
        {16007,"Rifle Impecável de Arcanita",3,"inv_weapon_rifle_03"},
        {16203,"Essência Eterna Maior",2,"inv_enchant_essenceeternallarge"},
        {21841,"Bolsa de Etertrama",2,"inv_misc_bag_23_netherweave"},
        {33470,"Friotrama",1,"inv_fabric_soulcloth"},
        {41599,"Bolsa de Friotrama",2,"inv_misc_bag_enchantedmageweave"},
        {54443,"Bolsa de Seribrasa",2,"inv_misc_bag_32"}
    }) do
        local id=item[1]
        data.info[tostring(id)]={itemID=id,name=item[2],quality=item[3],icon=INV_ICON..item[4],classID=equipment[id] and 4 or 7,
            reagent=not equipment[id],appearance=equipment[id] and id~=15085 and "faltando" or nil,expansion=0}
    end
    for _,extra in ipairs({{65891,"Frasco das Areias",4,"inv_misc_orb_01"},{65892,"Frasco Cristalino",1,"inv_potion_19"},{58088,"Frasco dos Ventos",1,"inv_potion_51"},{56850,"Óleo de Pedra",1,"inv_potion_91"}}) do
        data.info[tostring(extra[1])]={itemID=extra[1],name=extra[2],quality=extra[3],icon=INV_ICON..extra[4],classID=7}
    end
    for id,rows in pairs({
        [2325]={{"warband","warband",8}},
        [7076]={{"Seraphine","bank",6},{"warband","warband",4}},
        [7078]={{"Mirabel","bags",3}},
        [7080]={{"Mirabel","bank",7}},
        [7082]={{"Mirabel","bags",10}},
        [8150]={{"Thalyss","bank",2}},
        [8170]={{"Thalyss","bank",14},{"warband","warband",6}},
        [8171]={{"Thalyss","bags",3}},
        [9210]={{"warband","warband",12}},
        [12359]={{"Brontus","bags",40},{"Kaelthar","bank",20},{"warband","warband",30}},
        [12360]={{"Kaelthar","bags",12},{"Lunaris","bank",3}},
        [12363]={{"Lunaris","bags",4}},
        [12364]={{"Brontus","bank",2}},
        [12644]={{"Kaelthar","bags",2}},
        [12800]={{"Brontus","bags",1}},
        [12808]={{"Kaelthar","bank",4}},
        [12809]={{"Kaelthar","bank",1}},
        [12810]={{"Seraphine","bags",2},{"Kaelthar","bags",2}},
        [12811]={{"Seraphine","bank",1}},
        [13926]={{"Seraphine","bags",4}},
        [14047]={{"Seraphine","bank",40}},
        [14048]={{"Seraphine","bags",14},{"Mirabel","bags",6}},
        [14256]={{"Seraphine","bank",3}},
        [14341]={{"Seraphine","bags",5},{"Thalyss","bags",3}},
        [14342]={{"Seraphine","bags",4}},
        [15062]={{"Brontus","bank",1}},
        [15407]={{"Thalyss","bags",1}},
        [15417]={{"Thalyss","bags",14}},
        [16000]={{"Mirabel","bags",1}},
        [16203]={{"Seraphine","bags",9}},
        [33470]={{"Mirabel","bank",20}}
    }) do
        for _,row in ipairs(rows) do
            local char=byName[row[1]]
            data.tabs[#data.tabs+1]={item=tostring(id),owner=char and char.guid or "warband",kind=char and "char" or "warband",
                place=row[2],tab=1,count=row[3]}
        end
    end
    for _,recipe in ipairs({
        {16994,"Foice de Arcanita","fer","Kaelthar",12784,true,{{12360,20},{12810,6},{12644,2}},"Cai de Bannok Sinistracha · Pico da Rocha Negra","Martelo de Ferreiro"},
        {16988,"Martelo dos Titãs","fer","Kaelthar",12796,true,{{12359,50},{12360,15},{12809,4},{12810,6},{7076,10}},"Cai de Malaki, o Pálido · Stratholme","Martelo de Ferreiro"},
        {16991,"Aniquilador","fer","Kaelthar",12798,false,{{12359,40},{12360,12},{12808,10},{12364,8},{12644,2},{12810,4}},"Cai de Intendente Zigris · Pico da Rocha Negra","Martelo de Ferreiro"},
        {17187,"Transmutar: Arcanita","alq","Lunaris",12360,true,{{12359,1},{12363,1}},"Vendedor Alquimista Almofarrista · Tanaris","Pedra Filosofal"},
        {93328,"Frasco das Areias","alq","Lunaris",65891,false,{{65892,1},{65893,8},{58480,12},{58087,8},{58088,8},{56850,8}},"Arqueologia: Jarro Canópico (artefato tol'vir)",""},
        {19097,"Perneiras de Demossauro","cou","Thalyss",15062,true,{{15417,12},{15407,1},{14341,1}},"Vendedor Nergal · Cratera Un'Goro",""},
        {19098,"Armadura de Couro Maléfico","cou","Thalyss",15085,true,{{8170,20},{15407,2},{14256,2},{2325,4},{14341,2}},"Instrutor de Couraria (Clássica, 300)",""},
        {19047,"Pelego Rústico Curado","cou","Thalyss",15407,true,{{8171,1},{8150,1}},"Instrutor de Couraria (Clássica, 250)",""},
        {18456,"Vestimenta da Fé Verdadeira","alf","Seraphine",14154,true,{{14048,12},{14342,10},{12811,4},{13926,4},{9210,10},{14341,2}},"Cai de Balnazzar · Stratholme",""},
        {18457,"Veste do Arquimago","alf","Mirabel",14152,true,{{14048,12},{7078,10},{7082,10},{7076,10},{7080,10},{14341,2}},"Cai de Piromante Temerário · Pico da Rocha Negra",""},
        {17181,"Couro Encantado","enc","Seraphine",12810,true,{{8170,1},{16203,3}},"Instrutor de Encantamento (Clássico, 250)","Bastão Rúnico de Encantamento"},
        {19833,"Rifle Impecável de Arcanita","eng","Mirabel",16007,true,{{12360,10},{16000,2},{7078,2},{7076,2},{12800,2},{12810,2}},"Cai de Caçador Furtivo Esfolamusgo · Terras Pestilentas Orientais","Martelo de Ferreiro, Chave de Arco Voltaico"},
        {19795,"Tubo de Tório","eng","Mirabel",16000,true,{{12359,6}},"Instrutor de Engenharia (Clássica, 275)","Martelo de Ferreiro, Chave de Arco Voltaico"}
    }) do
        local id,name,key,who,output,learned,needs,source,tools=recipe[1],recipe[2],recipe[3],recipe[4],recipe[5],recipe[6],recipe[7],recipe[8],recipe[9]
        local g=byName[who].groups[prof[key][1]+(id==93328 and 10000 or 0)]
        local ids=P.DecodeIDs(g.recipes); ids[id]=learned; g.recipes=P.EncodeIDs(ids)
        local slots={}
        for _,need in ipairs(needs) do slots[#slots+1]={ids={need[1]},need=need[2]} end
        data.professions.cache[id]=P.EncodeDescriptor({output=output,slots=slots})
        data.recipeNames[id]={name=name}
        data.professionDetails[id]={source=source,tools=tools}
    end
    byName.Kaelthar.tracked=P.EncodeIDs({[16994]=true})
    byName.Mirabel.tracked=P.EncodeIDs({[19833]=true})
    data.profSelected=data.me.guid..":17187"
    return data
end

-- Dados exclusivamente da Identidade, usados nas capturas comparáveis. Nunca gravados no inventário.
local missionAchievements={
    {36,"O Império de Zul'Drak","achievement_zone_zuldrak_07",{"Sseratus","Akali","Em busca de aliados","Traição","Quetz'lun","O Anfiteatro da Angústia","A cruzada do Rei da Tempestade","A Patrulha Argêntea"},{1,2,3,4,5,6}},
    {38,"O pico dos ventos tempestuosos","achievement_zone_stormpeaks_07",{"A Defesa de K3","Invólucro de Norgannon","Para o Rei Gelonato","A história de Casco Feroz","Coração partido","Loken","O problema das harpias","A derrubada do Colosso de Ferro","Em busca de uma lenda","Pronto para ursar","Os filhos de Hodir"},{1,3,4,7,8,9,10,11}},
    {39,"Bacia adentro","achievement_zone_sholazar_07",{"À caça de presas maiores","Os guaxinantes","A Guardiã da Vida","Dentes, espinhos e garras","Os oráculos","A vigília da Bacia"},{1,2,3,4}},
    {40,"Coroa de Gelo: O destino final","achievement_zone_icecrown_07",{"Cruzado Brindeiro","Ensinado o significado do medo","O meu é meu, o seu é nosso","Malykriss: o forte torpe","O impensável","O coração do Lich Rei","Tomando a saronita","Desafiando o Flagelo","Aldur'thar: o portão da desolação"},{1,3,4,5,7,8}},
    {41,"Historiador de Nortúndria","achievement_zone_northrend_01",{"Na Tundra a diversão abundra!","Acampando no Ermo","O império de Zul'Drak","O pico dos ventos tempestuosos","Um tour pelo Fiorde","Por um triz na Serra Gris","Bacia adentro","Coroa de Gelo: O destino final"},{1,2,5,6}}
}
-- 0.59.0: abas Histórias e Conta, na composição do mockup (Identidade/nerdwow.js: CO_A 36 a 41, CQ_Q e CQ_ST). Só
-- conquistas de missão: as correntes lendárias do mockup ficam de fora, como no jogo (Dev/Missões.md). Personagens e
-- progresso fictícios; o registro de cada um sai das missões do exemplo do Registro (rows).
local storyQuests={
    [12516]="Colhendo bons frutos",[12730]="Convocação em Zol'Heb",[12883]="Ordens de Drakuru",[12713]="Traição",
    [12685]="Aqui se faz, aqui se paga",[12948]="O campeão da Angústia",[12919]="Vingança do Rei da Tempestade",[12596]="Pa'Troll",
    [12824]="Demolidor extraordinário",[12928]="Invólucro de Norgannon",[12876]="Convidados indesejáveis",[13058]="Mudando a direção do vento",
    [13064]="Rivalidade fraterna",[13047]="O Juízo",[12868]="Sirana Gritálgida",[13007]="O colosso de ferro",
    [12972]="Você vai precisar de um urso",[13001]="Forja da lança de Hodir",[12595]="Em busca de uma caça maior",
    [12540]="Apenas seguindo ordens",[12561]="Uma questão de confiança",[12614]="Agressão pós-parto",[12581]="O fardo de um herói",
    [12546]="Reivindicação",[13083]="Há luz na escuridão",[13235]="O gigante de carne campeão",[12899]="A Abóbada das Sombras",
    [13164]="O destino de Ruinassangue",[13219]="Batalha em Valhalas: o desafio final",[13364]="O gambito de Tirion",
    [13174]="Em meio à confusão",[13157]="O Pináculo dos Cruzados"}
local storySpecs={
    {36,"Concluir as histórias de Zul'Drak listadas abaixo.",{12516,12730,12883,12713,12685,12948,12919,12596}},
    {38,"Concluir as histórias dos Picos Tempestuosos listadas abaixo.",{12824,12928,12876,13058,13064,13047,12868,13007,false,12972,13001},{[9]=true}},
    {39,"Concluir as histórias da Bacia Sholazar listadas abaixo.",{12595,12540,12561,12614,12581,12546}},
    {40,"Concluir as histórias da Coroa de Gelo listadas abaixo.",{13083,13235,12899,13164,13219,13364,13174,13157,false}},
    {41,"Obter as conquistas de missões de Nortúndria listadas abaixo.",{false,false,"36","38",false,false,"39","40"},{[1]=true,[2]=true,[5]=true,[6]=true}}}
local storyDone={
    Lunaris={12824,12876,13058,12868,13007,12972,12595,12540,12561,12614,12516,12730,12883,12713,12685},
    Thalyss={13001,12948},Seraphine={},
    Kaelthar={13083,12899,13164,13219,13157,13174},Mirabel={},Brontus={}}
function Fixtures.AccountStories(rows,unregistered)
    local byID={}
    for _,a in ipairs(missionAchievements) do byID[a[1]]=a end
    local stories={}
    for _,spec in ipairs(storySpecs) do
        local a=byID[spec[1]]
        local story={key="a"..a[1],id=a[1],name=a[2],icon=INV_ICON..a[3],points=10,description=spec[2],account=true,
            meta=spec[1]==41,category="Nortúndria",chapters={}}
        for i,name in ipairs(a[4]) do
            local link=spec[3][i]
            story.chapters[i]={name=name,quest=type(link)=="number" and link or nil,sub=type(link)=="string" and tonumber(link) or nil,
                done=spec[4] and spec[4][i]==true or false}
        end
        stories[#stories+1]=story
    end
    local chars={}
    for _,person in ipairs(rows.people) do
        local done,log,count={},{},0
        for _,id in ipairs(storyDone[person.name] or {}) do done[id]=true end
        for _,v in ipairs(rows) do
            if v.name==person.name then
                log[v.id]=addon.QuestStories and addon.QuestStories.LogFraction(v) or 0
                count=count+1
            end
        end
        local missing=unregistered and unregistered[person.name]
        chars[#chars+1]={name=person.name,realm=person.realm,class=person.class,color=person.classColor,icon=person.icon,
            registered=not missing,done=missing and {} or done,log=log,logCount=count}
    end
    return {stories=stories,chars=chars,title=function(id) return storyQuests[id] end}
end
function Fixtures.AccountQuests()
    local rows={
        {
            id=12546,
            title="Reivindicação",
            description="Vá ao Avalanche, na Bacia Sholazar, e use a Runa Ômega para chamar o Etimidiano. Use-o para matar 200 Lacaios do Flagelo, Bythius, o Molda-carne, Urgreth das Mil Tumbas e Escarnizus. Quando concluir a tarefa, fale com o Avatar de Freya, na Bacia Sholazar.",
            area="Bacia Sholazar",
            areaOrder="sb",
            zoneIcon="Interface\\Icons\\achievement_zone_sholazar_07",
            type="História",
            chapter="A vigília da Bacia",
            name="Lunaris",
            class="DRUID",
            classColor="ff7c0a",
            current=true,
            tracked=true,
            ready=false,
            complete=false,
            achievement=39,
            project=false,
            objectives={{done=false,have=143,total=200},{done=true,have=1,total=1},{done=false,have=0,total=1},{done=false,have=0,total=1}},
            texts={{text="Lacaios do Flagelo destruídos"},{text="Bythius, o Molda-carne"},{text="Urgreth das Mil Tumbas"},{text="Escarnizus"}},
            links={}
        },
        {
            id=12581,
            title="O fardo de um herói",
            description="Mate Artruis, o Nefando. Mútli não poderá <acompanhá-lo/acompanhá-la> nesta tarefa.",
            area="Bacia Sholazar",
            areaOrder="sb",
            zoneIcon="Interface\\Icons\\achievement_zone_sholazar_07",
            type="História",
            chapter="Os oráculos",
            name="Lunaris",
            class="DRUID",
            classColor="ff7c0a",
            current=true,
            tracked=false,
            ready=false,
            complete=false,
            achievement=39,
            project=false,
            objectives={{done=false,have=0,total=1}},
            texts={{text="Artruis, o Nefando"}},
            links={}
        },
        {
            id=12928,
            title="Invólucro de Norgannon",
            description="Obtenha o Invólucro de Norgannon com o Arquivista Mecaton.",
            area="Picos Tempestuosos",
            areaOrder="sp",
            zoneIcon="Interface\\Icons\\achievement_zone_stormpeaks_07",
            type="História",
            chapter="Invólucro de Norgannon",
            name="Lunaris",
            class="DRUID",
            classColor="ff7c0a",
            current=true,
            tracked=false,
            ready=false,
            complete=false,
            achievement=38,
            project=false,
            objectives={{done=false,have=0,total=1}},
            texts={{text="Invólucro de Norgannon"}},
            links={}
        },
        {
            id=13047,
            title="O Juízo",
            description="Encontre Thorim perto do Templo da Sabedoria. Informe o resultado da luta ao Rei Iokkum em Dun Niffelem.",
            area="Picos Tempestuosos",
            areaOrder="sp",
            zoneIcon="Interface\\Icons\\achievement_zone_stormpeaks_07",
            type="História",
            chapter="Loken",
            name="Lunaris",
            class="DRUID",
            classColor="ff7c0a",
            current=true,
            tracked=true,
            ready=false,
            complete=false,
            achievement=38,
            project=false,
            objectives={{done=true,have=1,total=1},{done=false,have=0,total=1}},
            texts={{text="Trompa dos Picos"},{text="Testemunhar Ajuste de Contas"}},
            links={}
        },
        {
            id=13064,
            title="Rivalidade fraterna",
            description="Thorim quer que você ouça sua história.",
            area="Picos Tempestuosos",
            areaOrder="sp",
            zoneIcon="Interface\\Icons\\achievement_zone_stormpeaks_07",
            type="História",
            chapter="Coração partido",
            name="Lunaris",
            class="DRUID",
            classColor="ff7c0a",
            current=true,
            tracked=false,
            ready=false,
            complete=false,
            achievement=38,
            project=false,
            objectives={{done=false,have=0,total=1}},
            texts={{text="História de Thorim ouvida"}},
            links={}
        },
        {
            id=13064,
            title="Rivalidade fraterna",
            description="Thorim quer que você ouça sua história.",
            area="Picos Tempestuosos",
            areaOrder="sp",
            zoneIcon="Interface\\Icons\\achievement_zone_stormpeaks_07",
            type="História",
            chapter="Coração partido",
            name="Thalyss",
            class="HUNTER",
            classColor="aad372",
            current=false,
            tracked=false,
            ready=true,
            complete=true,
            achievement=38,
            project=false,
            objectives={{done=true,have=1,total=1}},
            texts={{text="História de Thorim ouvida"}},
            links={}
        },
        {
            id=12919,
            title="Vingança do Rei da Tempestade",
            description="Fale com Gymer para começar. Enquanto estiver em cima de Gymer, destrua 100 lacaios do Flagelo e mate Algar, o Escolhido, Thrym e o Príncipe Navarius. Apresente-se ao Cruzado MacKellar no Campo Avançado dos Cruzados ao cumprir a missão.",
            area="Zul'Drak",
            areaOrder="zd",
            zoneIcon="Interface\\Icons\\achievement_zone_zuldrak_07",
            type="História",
            chapter="A cruzada do Rei da Tempestade",
            name="Seraphine",
            class="PRIEST",
            classColor="ffffff",
            current=false,
            tracked=false,
            ready=false,
            complete=false,
            achievement=36,
            project=false,
            objectives={{done=false,have=64,total=100},{done=true,have=1,total=1},{done=false,have=0,total=1},{done=false,have=0,total=1}},
            texts={{text="Membros do Flagelo mortos"},{text="Algar, o Escolhido"},{text="Thrym"},{text="Príncipe Navarius"}},
            links={}
        },
        {
            id=7786,
            title="Trovejardus, o Perseguidor dos Ventos",
            description="Para libertar Trovejardus, o Perseguidor dos Ventos, de sua prisão, você deve entregar as metades direita e esquerda dos Grilhões do Perseguidor dos Ventos, 10 Barras de Elemêntio Encantadas e a Essência do Senhor do Fogo para o Grão-lorde Dimitriano em Silithus.",
            area="Silithus",
            areaOrder="si",
            zoneIcon="Interface\\Icons\\inv_sword_39",
            type="Lendária",
            chapter="Tormentária",
            name="Kaelthar",
            class="DEATHKNIGHT",
            classColor="c41e3a",
            current=false,
            tracked=true,
            ready=false,
            complete=false,
            project=false,
            objectives={{done=false,have=6,total=10},{done=true,have=1,total=1},{done=false,have=0,total=1},{done=true,have=1,total=1}},
            texts={{text="Barra de Elemêntio Encantada"},{text="Essência do Senhor do Fogo"},{text="Grilhões do Perseguidor dos Ventos"},{text="Grilhões do Perseguidor dos Ventos"}},
            links={}
        },
        {
            id=13364,
            title="O gambito de Tirion",
            description="Tirion Fordring, no Pináculo dos Cruzados, quer que você obtenha e vista um Capuz do Sectário Acólito e o encontre na entrada da Catedral das Trevas, a noroeste da Cidadela da Coroa de Gelo.",
            area="Coroa de Gelo",
            areaOrder="ic",
            zoneIcon="Interface\\Icons\\achievement_zone_icecrown_07",
            type="História",
            chapter="O coração do Lich Rei",
            name="Kaelthar",
            class="DEATHKNIGHT",
            classColor="c41e3a",
            current=false,
            tracked=false,
            ready=false,
            complete=false,
            achievement=40,
            project=false,
            objectives={{done=false,have=0,total=1},{done=true,have=1,total=1}},
            texts={{text="O gambito de Tirion"},{text="Capuz do Sectário Acólito"}},
            links={}
        },
        {
            id=24548,
            title="O trono fragmentado",
            description="O Grão-lorde Dárion Mograine quer que você colete 50 Estilhaços Sombrigélidos. Os Estilhaços Sombrigélidos só podem ser obtidos no modo de 25 pessoas.",
            area="Cidadela da Coroa de Gelo",
            areaOrder="cg",
            zoneIcon="Interface\\Icons\\inv_axe_113",
            type="Lendária",
            chapter="Lamento Sombrio",
            name="Kaelthar",
            class="DEATHKNIGHT",
            classColor="c41e3a",
            current=false,
            tracked=false,
            ready=false,
            complete=false,
            project=false,
            objectives={{done=false,have=37,total=50}},
            texts={{text="Fragmento Sombrigélido"}},
            links={}
        },
        {
            id=12596,
            title="Pa'Troll",
            description="O Comandante Kunz, na Fortaleza Argêntea, quer que você vá até os quatro postos da Cruzada Argêntea, siga as ordens dos líderes de cada um e depois se apresente novamente a ele. O Capitão Brandão e o Capitão Ruperto estão em Drak'Sotra, a sudeste daqui. O Capitão Grondel está em Draz'Agal, a leste. O Alquimista Bacamarte está em Heb'Valok, ao norte.",
            area="Zul'Drak",
            areaOrder="zd",
            zoneIcon="Interface\\Icons\\achievement_zone_zuldrak_07",
            type="História",
            chapter="A Patrulha Argêntea",
            name="Mirabel",
            class="MAGE",
            classColor="3fc7eb",
            current=false,
            tracked=false,
            ready=false,
            complete=false,
            achievement=36,
            project=false,
            objectives={{done=true,have=1,total=1},{done=true,have=1,total=1},{done=false,have=0,total=1},{done=false,have=0,total=1}},
            texts={{text="Tarefa do Capitão Brandão"},{text="Tarefa do Capitão Ruperto"},{text="Tarefa do Capitão Grondel"},{text="Tarefa do Alquimista Bacamarte"}},
            links={}
        }
    }
    rows.defaultWho="Lunaris"
    -- 0.59.1: reino fictício, para a dica das colunas da aba Conta (nome, reino e classe).
    rows.people={
        {name="Lunaris",realm="Exemplo",class="DRUID",classColor="ff7c0a",icon="Interface\\Icons\\classicon_druid"},
        {name="Thalyss",realm="Exemplo",class="HUNTER",classColor="aad372",icon="Interface\\Icons\\classicon_hunter"},
        {name="Seraphine",realm="Exemplo",class="PRIEST",classColor="ffffff",icon="Interface\\Icons\\classicon_priest"},
        {name="Kaelthar",realm="Exemplo",class="DEATHKNIGHT",classColor="c41e3a",icon="Interface\\Icons\\classicon_deathknight"},
        {name="Mirabel",realm="Exemplo",class="MAGE",classColor="3fc7eb",icon="Interface\\Icons\\classicon_mage"},
        {name="Brontus",realm="Exemplo",class="WARRIOR",classColor="c69b6d",icon="Interface\\Icons\\classicon_warrior"}
    }
    rows.achievementCount=#missionAchievements
    local achievements={}
    for _,achievement in ipairs(missionAchievements) do achievements[achievement[1]]=achievement end
    for _,row in ipairs(rows) do
        if row.reward=="Sem recompensa informada" then row.reward=nil end
        local achievement=achievements[row.achievement]
        if achievement then
            row.links={{tab=3,id=row.achievement,title=achievement[2],chapter=row.chapter,have=#achievement[5],need=#achievement[4]}}
        end
    end
    rows.stories=Fixtures.AccountStories(rows)
    return rows
end

function Fixtures.AccountCollections()
    local data={
        visual=true,
        now=100,
        resetText="terça, 08/12, 12:00 (Brasília)",
        mountCount=387,
        chars={
            {
                guid="Lunaris",
                name="Lunaris",
                class="DRUID",
                classColor="ff7c0a",
                icon="Interface\\Icons\\classicon_druid",
                realm="Exemplo",
                faction="Alliance",
                mounts={
                    locks={},
                    kills={[32458]=500,[50818]=500,[69224]=500,[77067]=500,[87771]=500,["t:49623"]=500},
                    tracks={
                        [32458]={active=false,attempts=31},
                        [45693]={active=false,attempts=14},
                        [50818]={active=true,attempts=23},
                        [63041]={active=false,attempts=16},
                        [69224]={active=true,attempts=20},
                        [77067]={active=false,attempts=11},
                        [87771]={active=false,attempts=42},
                        ["t:19019"]={active=true,attempts=0}
                    }
                }
            },
            {
                guid="Thalyss",
                name="Thalyss",
                class="HUNTER",
                classColor="aad372",
                icon="Interface\\Icons\\classicon_hunter",
                realm="Exemplo",
                faction="Alliance",
                mounts={
                    locks={},
                    kills={[32768]=500,[50818]=500,[87771]=500,["t:49623"]=500},
                    tracks={[32458]={active=false,attempts=12},[50818]={active=false,attempts=18},[69224]={active=false,attempts=0},[87771]={active=false,attempts=30},["t:19019"]={active=false,attempts=0}}
                }
            },
            {
                guid="Seraphine",
                name="Seraphine",
                class="PRIEST",
                classColor="ffffff",
                icon="Interface\\Icons\\classicon_priest",
                realm="Exemplo",
                faction="Alliance",
                mounts={locks={},kills={[69224]=500},tracks={[45693]={active=false,attempts=4},[50818]={active=false,attempts=0},[69224]={active=false,attempts=7},["t:19019"]={active=false,attempts=0}}}
            },
            {
                guid="Kaelthar",
                name="Kaelthar",
                class="DEATHKNIGHT",
                classColor="c41e3a",
                icon="Interface\\Icons\\classicon_deathknight",
                realm="Exemplo",
                faction="Alliance",
                mounts={
                    locks={},
                    kills={[87771]=500,["t:32837"]=500,["t:32838"]=500},
                    tracks={
                        [50818]={active=false,attempts=9},
                        [69224]={active=false,attempts=0},
                        [87771]={active=false,attempts=28},
                        ["t:19019"]={active=false,attempts=9},
                        ["t:32837"]={active=false,attempts=6},
                        ["t:32838"]={active=false,attempts=6},
                        ["t:49623"]={active=false,attempts=12}
                    }
                }
            },
            {
                guid="Mirabel",
                name="Mirabel",
                class="MAGE",
                classColor="3fc7eb",
                icon="Interface\\Icons\\classicon_mage",
                realm="Exemplo",
                faction="Alliance",
                mounts={locks={},kills={},tracks={[50818]={active=false,attempts=0},[69224]={active=false,attempts=0},["t:19019"]={active=false,attempts=0}}}
            },
            {
                guid="Brontus",
                name="Brontus",
                class="WARRIOR",
                classColor="c69b6d",
                icon="Interface\\Icons\\classicon_warrior",
                realm="Exemplo",
                faction="Alliance",
                mounts={
                    locks={},
                    kills={["t:19019"]=500},
                    tracks={
                        [50818]={active=false,attempts=0},
                        [69224]={active=false,attempts=0},
                        ["t:19019"]={active=false,attempts=9},
                        ["t:32837"]={active=false,attempts=3},
                        ["t:32838"]={active=false,attempts=3}
                    }
                }
            }
        },
        rows={
            {
                id=50818,
                project=true,
                item=50818,
                name="Rédeas do Invencível",
                key="redeas do invencivel",
                icon="Interface\\Icons\\ability_mount_pegasus",
                quality=4,
                description="O famoso cavalo de Arthas Menethil, que serviu seu mestre em vida e, depois, na morte. É preciso muita força para cavalgá-lo.",
                owned=false,
                kindLabel="Montaria · ligada à conta",
                source="chefe",
                sourceText="O Lich Rei · Cidadela da Coroa de Gelo",
                exp="wotlk",
                usable=true,
                drop={name="O Lich Rei",place="Cidadela da Coroa de Gelo",exp="wotlk",map=50818,index=1,boss=50818,difficulty=1,chance=0.77,reference="Wowhead"}
            },
            {
                id=32458,
                item=32458,
                name="Cinzas de Al'ar",
                key="cinzas de al'ar",
                icon="Interface\\Icons\\inv_misc_summerfest_brazierorange",
                quality=4,
                description="Al'ar era o animal de estimação de Kael'thas Andassol. O elfo gostava de se gabar que a morte jamais levaria seu bichinho. Parece que tinha razão.",
                owned=false,
                kindLabel="Montaria voadora · ligada à conta",
                source="chefe",
                sourceText="Kael'thas Andassol · O Olho, Bastilha da Tormenta",
                exp="tbc",
                usable=true,
                drop={name="Kael'thas Andassol",place="O Olho, Bastilha da Tormenta",exp="tbc",map=32458,index=1,boss=32458,difficulty=1,chance=1.7,reference="Wowhead"}
            },
            {
                id=45693,
                item=45693,
                name="Cabeça de Mimiron",
                key="cabeca de mimiron",
                icon="Interface\\Icons\\inv_misc_enggizmos_03",
                quality=4,
                description="Esta obra de engenharia titânica era o tesouro do Deus Antigo Yogg-Saron. Atualmente, é a maior cabeça de gnomo mecânica de toda Azeroth.",
                owned=false,
                kindLabel="Montaria voadora · ligada à conta",
                source="chefe",
                sourceText="Yogg-Saron · Ulduar",
                exp="wotlk",
                usable=true,
                drop={name="Yogg-Saron",place="Ulduar",exp="wotlk",map=45693,index=1,boss=45693,difficulty=1,chance=0.98,reference="Wowhead"}
            },
            {
                id=32768,
                item=32768,
                name="Rédeas do Senhor dos Corvos",
                key="redeas do senhor dos corvos",
                icon="Interface\\Icons\\inv-mount_raven_54",
                quality=4,
                description="Os outros foram esquecidos e caminham sob o chão, as asas atadas pela vergonha.",
                owned=true,
                kindLabel="Montaria · ligada à conta",
                source="chefe",
                sourceText="Anzu · Salões dos Sethekk (Heroico)",
                exp="tbc",
                usable=true,
                drop={name="Anzu",place="Salões dos Sethekk (Heroico)",exp="tbc",map=32768,index=1,boss=32768,difficulty=1,chance=1.61,reference="Wowhead"}
            },
            {
                id=63041,
                item=63041,
                name="Rédeas do Draco do Vento Sul",
                key="redeas do draco do vento sul",
                icon="Interface\\Icons\\inv_misc_stormdragonpurple",
                quality=4,
                description="Gentil feito a brisa suave, como o nome sugere.",
                owned=true,
                kindLabel="Montaria voadora · ligada à conta",
                source="chefe",
                sourceText="Al'Akir · Trono dos Quatro Ventos",
                exp="cata",
                usable=true,
                drop={name="Al'Akir",place="Trono dos Quatro Ventos",exp="cata",map=63041,index=1,boss=63041,difficulty=1}
            },
            {
                id=69224,
                item=69224,
                name="Ovo Fumegante de Millagazor",
                key="ovo fumegante de millagazor",
                icon="Interface\\Icons\\inv_misc_orb_05",
                quality=4,
                description="Reza a lenda que a linhagem dos puro-sangue remonta à criação das Terras do Fogo.",
                owned=false,
                kindLabel="Montaria voadora · ligada à conta",
                source="chefe",
                sourceText="Ragnaros · Terras do Fogo",
                exp="cata",
                usable=true,
                drop={name="Ragnaros",place="Terras do Fogo",exp="cata",map=69224,index=1,boss=69224,difficulty=1}
            },
            {
                id=77067,
                item=77067,
                name="Rédeas do Draco Fulgurante",
                key="redeas do draco fulgurante",
                icon="Interface\\Icons\\ability_mount_drake_red",
                quality=4,
                description="Os Dracos Fulgurantes possuem uma paixão imensa pela vida e são considerados por muitos uma das cavalgaduras mais fiéis de toda Azeroth.",
                owned=false,
                kindLabel="Montaria voadora · ligada à conta",
                source="chefe",
                sourceText="Fragmento de Elemêntio · Alma Dragônica",
                exp="cata",
                usable=true,
                drop={name="Fragmento de Elemêntio",place="Alma Dragônica",exp="cata",map=77067,index=1,boss=77067,difficulty=1}
            },
            {
                id=44168,
                item=44168,
                name="Rédeas do Protodraco Perdido no Tempo",
                key="redeas do protodraco perdido no tempo",
                icon="Interface\\Icons\\ability_mount_drake_proto",
                quality=4,
                description="A única razão de ser do tempo é não deixar que aconteça tudo de uma só vez.",
                owned=false,
                kindLabel="Montaria voadora · ligada à conta",
                source="raro",
                sourceText="Protodraco Perdido no Tempo · Picos Tempestuosos",
                exp="wotlk",
                usable=true,
                drop={name="Protodraco Perdido no Tempo",place="Picos Tempestuosos",exp="wotlk",map=44168,index=1,boss=44168,difficulty=1,chance=98.68,reference="Wowhead"}
            },
            {
                id=43962,
                item=43962,
                name="Rédeas do Urso Polar Branco",
                key="redeas do urso polar branco",
                icon="Interface\\Icons\\ability_mount_polarbear_white",
                quality=4,
                description="Os vraikais acreditam que usar um colar de garras de urso polar concede forças sobrenaturais ao portador.",
                owned=true,
                kindLabel="Montaria · ligada à conta",
                source="outro",
                sourceText="Espólios das Hyldnir · Picos Tempestuosos",
                exp="wotlk",
                usable=true
            },
            {
                id=13335,
                item=13335,
                name="Rédeas do Corcel da Morte",
                key="redeas do corcel da morte",
                icon="Interface\\Icons\\ability_mount_undeadhorse",
                quality=4,
                description="Quando o Barão Rivendare se tornou campeão do Flagelo, ele condenou seu cavalo favorito a acompanhá-lo na morte-viva.",
                owned=true,
                kindLabel="Montaria · ligada à conta",
                source="chefe",
                sourceText="Lorde Aurius Rivendare · Stratholme",
                exp="classic",
                usable=true
            },
            {
                id=30480,
                item=30480,
                name="Rédeas do Cavalo de Guerra Fogoso",
                key="redeas do cavalo de guerra fogoso",
                icon="Interface\\Icons\\ability_mount_dreadsteed",
                quality=4,
                description="Um dos cavalos mais tinhosos dos estábulos de Karazhan.",
                owned=true,
                kindLabel="Montaria · ligada à conta",
                source="chefe",
                sourceText="Attumen, o Caçador · Karazhan",
                exp="tbc",
                usable=true,
                drop={name="Attumen, o Caçador",place="Karazhan",exp="tbc",map=30480,index=1,boss=30480,difficulty=1}
            },
            {
                id=87771,
                item=87771,
                name="Rédeas da Serpente das Nuvens de Ônix Celestial",
                key="redeas da serpente das nuvens de onix celestial",
                icon="Interface\\Icons\\inv_pandarenserpentgodmount_black",
                quality=4,
                description="Ao nascer, o corpo da Serpente das Nuvens de Ônix Celestial é coberto por escamas violeta. Ao longo do tempo, as escamas escurecem até ficar da cor do ônix.",
                owned=false,
                kindLabel="Montaria voadora · ligada à conta",
                source="chefe",
                sourceText="Sha da Raiva · Monte Kun-Lai",
                exp="mop",
                usable=true,
                drop={name="Sha da Raiva",place="Monte Kun-Lai",exp="mop",map=87771,index=1,boss=87771,difficulty=1,chance=0.28,reference="Wowhead"}
            },
            {
                id=44160,
                project=true,
                item=44160,
                name="Rédeas do Protodraco Vermelho",
                key="redeas do protodraco vermelho",
                icon="Interface\\Icons\\ability_mount_drake_proto",
                quality=4,
                description="Os vraikais foram os primeiros a perceber seu potencial. Ou os segundos, dependendo do ponto de vista.",
                owned=false,
                kindLabel="Montaria voadora · ligada à conta",
                source="conquista",
                sourceText="A Glória do Herói",
                exp="wotlk",
                usable=true
            },
            {
                id=44177,
                item=44177,
                name="Rédeas do Protodraco Violeta",
                key="redeas do protodraco violeta",
                icon="Interface\\Icons\\ability_mount_drake_proto",
                quality=4,
                description="Fico me perguntando se as coisas seriam diferentes se os titãs tivessem elevado uma revoada de dragões a mais.",
                owned=false,
                kindLabel="Montaria voadora · ligada à conta",
                source="conquista",
                sourceText="Um ano de luta, um ano de conquistas",
                exp="wotlk",
                usable=true
            },
            {
                id=84101,
                item=84101,
                name="Rédeas do Grande Iaque da Expedição",
                key="redeas do grande iaque da expedicao",
                icon="Interface\\Icons\\ability_mount_travellersyakmount",
                quality=4,
                owned=false,
                kindLabel="Montaria · ligada à conta",
                source="vendedor",
                sourceText="Vendedor grumle · Monte Kun-Lai",
                exp="mop",
                usable=true
            },
            {
                id=44235,
                item=44235,
                name="Rédeas do Mamute Túndrico do Viajante",
                key="redeas do mamute tundrico do viajante",
                icon="Interface\\Icons\\ability_mount_mammoth_brown",
                quality=4,
                owned=false,
                kindLabel="Montaria · ligada à conta",
                source="vendedor",
                sourceText="Mei Francis · Dalaran",
                exp="wotlk",
                usable=true
            },
            {
                id=65891,
                item=65891,
                name="Frasco das Areias",
                key="frasco das areias",
                icon="Interface\\Icons\\inv_alchemy_potion_06",
                quality=4,
                owned=false,
                kindLabel="Montaria voadora · ligada à conta",
                source="criação",
                sourceText="Alquimia de Cataclysm (receita da Arqueologia)",
                exp="cata",
                usable=true
            }
        },
        tmog={
            {
                id="t:19019",
                item=19019,
                project=true,
                name="Tormentária, Lâmina Sagrada do Perseguidor dos Ventos",
                key="tormentaria, lamina sagrada do perseguidor dos ventos",
                icon="Interface\\Icons\\inv_sword_39",
                quality=5,
                owned=false,
                kind="arma",
                kindLabel="Espada · uma mão",
                source="missão",
                sourceText="Erga-se, Tormentária! · Silithus",
                exp="classic",
                usable=true,
                classes={HUNTER=true,DEATHKNIGHT=true,MAGE=true,WARRIOR=true},
                drop={name="Erga-se, Tormentária!",place="Silithus",exp="classic",map=19019,index=1,boss=19019,difficulty=1}
            },
            {
                id="t:32837",
                item=32837,
                name="Glaive de Guerra de Azzinoth",
                key="glaive de guerra de azzinoth",
                icon="Interface\\Icons\\inv_weapon_glave_01",
                quality=5,
                owned=false,
                kind="arma",
                kindLabel="Espada · mão principal",
                source="chefe",
                sourceText="Illidan Tempesfúria · Templo Negro",
                exp="tbc",
                usable=true,
                classes={WARRIOR=true,DEATHKNIGHT=true},
                drop={name="Illidan Tempesfúria",place="Templo Negro",exp="tbc",map=32837,index=1,boss=32837,difficulty=1,chance=4.29,reference="Wowhead"}
            },
            {
                id="t:32838",
                item=32838,
                name="Glaive de Guerra de Azzinoth",
                key="glaive de guerra de azzinoth",
                icon="Interface\\Icons\\inv_weapon_glave_01",
                quality=5,
                owned=false,
                kind="arma",
                kindLabel="Espada · mão secundária",
                source="chefe",
                sourceText="Illidan Tempesfúria · Templo Negro",
                exp="tbc",
                usable=true,
                classes={WARRIOR=true,DEATHKNIGHT=true},
                drop={name="Illidan Tempesfúria",place="Templo Negro",exp="tbc",map=32838,index=1,boss=32838,difficulty=1,chance=4.22,reference="Wowhead"}
            },
            {
                id="t:34334",
                item=34334,
                name="Thori'dal, a Fúria das Estrelas",
                key="thori'dal, a furia das estrelas",
                icon="Interface\\Icons\\inv_weapon_bow_39",
                quality=5,
                description="A energia da Nascente do Sol corre através de Thori'dal.",
                owned=true,
                kind="arma",
                kindLabel="Arco",
                source="chefe",
                sourceText="Kil'jaeden",
                exp="tbc",
                usable=true,
                classes={HUNTER=true},
                drop={name="Kil'jaeden",place="Local não informado",exp="tbc",map=34334,index=1,boss=34334,difficulty=1,chance=6.41,reference="Wowhead"}
            },
            {
                id="t:46017",
                item=46017,
                name="Val'anyr, o Martelo dos Reis Antigos",
                key="val'anyr, o martelo dos reis antigos",
                icon="Interface\\Icons\\inv_mace_99",
                quality=5,
                description="O poder da criação corre através dessa arma.",
                owned=false,
                kind="arma",
                kindLabel="Maça · uma mão",
                source="missão",
                sourceText="30 Fragmentos de Val'anyr · Ulduar",
                exp="wotlk",
                usable=true,
                classes={DRUID=true,PRIEST=true}
            },
            {
                id="t:49623",
                item=49623,
                name="Lamento Sombrio",
                key="lamento sombrio",
                icon="Interface\\Icons\\inv_axe_113",
                quality=5,
                owned=false,
                kind="arma",
                kindLabel="Machado · duas mãos",
                source="missão",
                sourceText="O trono fragmentado · Cidadela da Coroa de Gelo",
                exp="wotlk",
                usable=true,
                classes={WARRIOR=true,DEATHKNIGHT=true},
                drop={name="O trono fragmentado",place="Cidadela da Coroa de Gelo",exp="wotlk",map=49623,index=1,boss=49623,difficulty=1}
            },
            {
                id="t:71086",
                item=71086,
                name="Fúria do Dragão, o Descanso de Tarecgosa",
                key="furia do dragao, o descanso de tarecgosa",
                icon="Interface\\Icons\\stave_2h_tarecgosa_e_01stagefinal",
                quality=5,
                owned=true,
                kind="arma",
                kindLabel="Cajado · duas mãos",
                source="missão",
                sourceText="Corrente de missões lendária · Terras do Fogo",
                exp="cata",
                usable=true,
                classes={DRUID=true,PRIEST=true,MAGE=true}
            },
            {
                id="t:23192",
                item=23192,
                name="Tabardo da Cruzada Escarlate",
                key="tabardo da cruzada escarlate",
                icon="Interface\\Icons\\inv_tabard_scarletcrusade_b_01",
                quality=2,
                owned=false,
                kind="armadura",
                kindLabel="Tabardo",
                source="chefe",
                sourceText="Mestre Armeiro Harlan",
                exp="classic",
                usable=true,
                drop={name="Mestre Armeiro Harlan",place="Local não informado",exp="classic",map=23192,index=1,boss=23192,difficulty=1,chance=1.3,reference="Wowhead"}
            }
        },
        ach={
            {
                achievement=12933,
                id="a:12933",
                example={
                    tracks={[12933]=true},
                    Lunaris={values={[1]=388},done=false,fraction=0.9675},
                    Thalyss={values={[1]=388},done=false,fraction=0.9675},
                    Seraphine={values={[1]=388},done=false,fraction=0.9675},
                    Kaelthar={values={[1]=388},done=false,fraction=0.9675},
                    Mirabel={values={[1]=388},done=false,fraction=0.9675},
                    Brontus={values={[1]=388},done=false,fraction=0.9675},
                    aurora={values={[1]=388},done=false,fraction=0.9675}
                },
                source="Coleções",
                category="Coleções",
                name="Uma horda de cascos",
                key="uma horda de cascos",
                description="Obter 400 montarias (utilizáveis por um único personagem).",
                hay="Uma horda de cascos Coleções Obter 400 montarias (utilizáveis por um único personagem).",
                reward="Gadanhovil Frenético",
                account=true,
                owned=false,
                points=10,
                icon="Interface\\Icons\\ability_mount_fireravengodmountgreen",
                fraction=0.9675,
                criteria={{name="Obter 400 montarias",need=400}}
            },
            {
                achievement=9599,
                id="a:9599",
                example={
                    tracks={},
                    Lunaris={values={[1]=1},done=true,fraction=1},
                    Thalyss={values={[1]=1},done=true,fraction=1},
                    Seraphine={values={[1]=1},done=true,fraction=1},
                    Kaelthar={values={[1]=1},done=true,fraction=1},
                    Mirabel={values={[1]=1},done=true,fraction=1},
                    Brontus={values={[1]=1},done=true,fraction=1},
                    aurora={values={[1]=1},done=true,fraction=1}
                },
                source="Coleções",
                category="Coleções",
                name="Montacular",
                key="montacular",
                description="Obter 250 montarias (utilizáveis por um único personagem).",
                hay="Montacular Coleções Obter 250 montarias (utilizáveis por um único personagem).",
                reward="Falcão de Fogovil",
                account=true,
                owned=true,
                points=10,
                icon="Interface\\Icons\\ability_mount_fireravengodmountgreen",
                fraction=1,
                criteria={{name="Obter 250 montarias",need=250}}
            },
            {
                achievement=7860,
                id="a:7860",
                example={
                    tracks={},
                    Lunaris={values={[1]=1},done=true,fraction=1},
                    Thalyss={values={[1]=1},done=true,fraction=1},
                    Seraphine={values={[1]=1},done=true,fraction=1},
                    Kaelthar={values={[1]=1},done=true,fraction=1},
                    Mirabel={values={[1]=1},done=true,fraction=1},
                    Brontus={values={[1]=1},done=true,fraction=1},
                    aurora={values={[1]=1},done=true,fraction=1}
                },
                source="Coleções",
                category="Coleções",
                name="Vamos precisar de mais selas...",
                key="vamos precisar de mais selas...",
                description="Obter 150 montarias (utilizáveis por um único personagem).",
                hay="Vamos precisar de mais selas... Coleções Obter 150 montarias (utilizáveis por um único personagem).",
                reward="Fio de Pipa Pandarênica de Jade",
                account=true,
                owned=true,
                points=10,
                icon="Interface\\Icons\\ability_mount_pandarenkitemount_green",
                fraction=1,
                criteria={{name="Obter 150 montarias",need=150}}
            },
            {
                achievement=2536,
                id="a:2536",
                example={
                    tracks={},
                    Lunaris={values={[1]=1},done=true,fraction=1},
                    Thalyss={values={[1]=1},done=true,fraction=1},
                    Seraphine={values={[1]=1},done=true,fraction=1},
                    Kaelthar={values={[1]=1},done=true,fraction=1},
                    Mirabel={values={[1]=1},done=true,fraction=1},
                    Brontus={values={[1]=1},done=true,fraction=1},
                    aurora={values={[1]=1},done=true,fraction=1}
                },
                source="Coleções",
                category="Coleções",
                name="Montes de montarias",
                key="montes de montarias",
                description="Obter 100 montarias (utilizáveis por um único personagem).",
                hay="Montes de montarias Coleções Obter 100 montarias (utilizáveis por um único personagem).",
                reward="Falcodrago Azul",
                account=true,
                owned=true,
                points=10,
                icon="Interface\\Icons\\ability_hunter_pet_dragonhawk",
                fraction=1,
                criteria={{name="Obter 100 montarias",need=100}}
            },
            {
                achievement=2143,
                id="a:2143",
                example={
                    tracks={},
                    Lunaris={values={[1]=1},done=true,fraction=1},
                    Thalyss={values={[1]=1},done=true,fraction=1},
                    Seraphine={values={[1]=1},done=true,fraction=1},
                    Kaelthar={values={[1]=1},done=true,fraction=1},
                    Mirabel={values={[1]=1},done=true,fraction=1},
                    Brontus={values={[1]=1},done=true,fraction=1},
                    aurora={values={[1]=1},done=true,fraction=1}
                },
                source="Coleções",
                category="Coleções",
                name="Rei do gado",
                key="rei do gado",
                description="Obter 50 montarias (utilizáveis por um único personagem).",
                hay="Rei do gado Coleções Obter 50 montarias (utilizáveis por um único personagem).",
                reward="Rédeas do Draco Albino",
                account=true,
                owned=true,
                points=10,
                icon="Interface\\Icons\\ability_mount_mammoth_black",
                fraction=1,
                criteria={{name="Obter 50 montarias",need=50}}
            },
            {
                achievement=2136,
                id="a:2136",
                example={
                    tracks={[2136]=true},
                    Lunaris={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [23]=1,
                            [24]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1,
                            [29]=1,
                            [30]=1,
                            [31]=1,
                            [34]=1,
                            [35]=1,
                            [36]=1,
                            [37]=1
                        },
                        done=false,
                        fraction=0.8648648648648649
                    },
                    Thalyss={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [23]=1,
                            [24]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1,
                            [29]=1,
                            [30]=1,
                            [31]=1,
                            [34]=1,
                            [35]=1,
                            [36]=1,
                            [37]=1
                        },
                        done=false,
                        fraction=0.8648648648648649
                    },
                    Seraphine={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [23]=1,
                            [24]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1,
                            [29]=1,
                            [30]=1,
                            [31]=1,
                            [34]=1,
                            [35]=1,
                            [36]=1,
                            [37]=1
                        },
                        done=false,
                        fraction=0.8648648648648649
                    },
                    Kaelthar={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [23]=1,
                            [24]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1,
                            [29]=1,
                            [30]=1,
                            [31]=1,
                            [34]=1,
                            [35]=1,
                            [36]=1,
                            [37]=1
                        },
                        done=false,
                        fraction=0.8648648648648649
                    },
                    Mirabel={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [23]=1,
                            [24]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1,
                            [29]=1,
                            [30]=1,
                            [31]=1,
                            [34]=1,
                            [35]=1,
                            [36]=1,
                            [37]=1
                        },
                        done=false,
                        fraction=0.8648648648648649
                    },
                    Brontus={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [23]=1,
                            [24]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1,
                            [29]=1,
                            [30]=1,
                            [31]=1,
                            [34]=1,
                            [35]=1,
                            [36]=1,
                            [37]=1
                        },
                        done=false,
                        fraction=0.8648648648648649
                    },
                    aurora={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [23]=1,
                            [24]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1,
                            [29]=1,
                            [30]=1,
                            [31]=1,
                            [34]=1,
                            [35]=1,
                            [36]=1,
                            [37]=1
                        },
                        done=false,
                        fraction=0.8648648648648649
                    }
                },
                source="Masmorras e Raides",
                category="Masmorras e Raides",
                name="A Glória do Herói",
                key="a gloria do heroi",
                description="Obter as conquistas de masmorra heroica listadas abaixo.",
                hay="A Glória do Herói Masmorras e Raides Obter as conquistas de masmorra heroica listadas abaixo.",
                reward="Rédeas do Protodraco Vermelho",
                rewardItem=44160,
                account=true,
                owned=false,
                points=25,
                icon="Interface\\Icons\\inv_helmet_25",
                fraction=0.8648648648648649,
                criteria={
                    {name="Com limão e gelo",need=1},
                    {name="Frio Intenso",need=1},
                    {name="Testemunha ocular",need=1},
                    {name="Bora! Bora!",need=1},
                    {name="Respeite os mais velhos",need=1},
                    {name="Sem sumição",need=1},
                    {name="Ah, de Novos?",need=1},
                    {name="Trancar por fora!",need=1},
                    {name="Causando Caos",need=1},
                    {name="Mata rábido!",need=1},
                    {name="Um pote até aqui de mágoa",need=1},
                    {name="Abuse e Ooze",need=1},
                    {name="Choque de monstro",need=1},
                    {name="Expurgo temporal",need=1},
                    {name="O incrível Hulk",need=1},
                    {name="Em cima da cama, embaixo da Skadi",need=1},
                    {name="Cavalga-draco experiente",need=1},
                    {name="Caos Rubi",need=1},
                    {name="Caos Âmbar",need=1},
                    {name="Transtorno Tripolar",need=1},
                    {name="Teoria do caos",need=1},
                    {name="Hadronox negado",need=1},
                    {name="Rápido e indolor",need=1},
                    {name="Trabalho Voluntário",need=1},
                    {name="Corta o Dred",need=1},
                    {name="Defesa? Que defesa?",need=1},
                    {name="Desidratação",need=1},
                    {name="Mas que Ecka!",need=1},
                    {name="Cobras... odeio cobras!",need=1},
                    {name="Vote em Brann como prefeito",need=1},
                    {name="Matando tempo",need=1},
                    {name="Resistente a choque",need=1},
                    {name="Zumbifesta!",need=1},
                    {name="Essa Skadi é pra ficar aqui fora",need=1},
                    {name="Ruína do Rei",need=1},
                    {name="É bom valer a pena",need=1},
                    {name="Caos Esmeralda",need=1}
                }
            },
            {
                achievement=2144,
                id="a:2144",
                example={
                    tracks={},
                    Lunaris={values={[1]=1,[2]=1,[3]=1,[4]=1,[6]=1,[7]=1},done=false,fraction=0.75},
                    Thalyss={values={[1]=1,[2]=1,[3]=1,[4]=1,[6]=1,[7]=1},done=false,fraction=0.75},
                    Seraphine={values={[1]=1,[2]=1,[3]=1,[4]=1,[6]=1,[7]=1},done=false,fraction=0.75},
                    Kaelthar={values={[1]=1,[2]=1,[3]=1,[4]=1,[6]=1,[7]=1},done=false,fraction=0.75},
                    Mirabel={values={[1]=1,[2]=1,[3]=1,[4]=1,[6]=1,[7]=1},done=false,fraction=0.75},
                    Brontus={values={[1]=1,[2]=1,[3]=1,[4]=1,[6]=1,[7]=1},done=false,fraction=0.75},
                    aurora={values={[1]=1,[2]=1,[3]=1,[4]=1,[6]=1,[7]=1},done=false,fraction=0.75}
                },
                source="Eventos Globais",
                category="Eventos Globais",
                name="Um ano de luta, um ano de conquistas",
                key="um ano de luta, um ano de conquistas",
                description="Obter as conquistas dos eventos globais listadas abaixo.",
                hay="Um ano de luta, um ano de conquistas Eventos Globais Obter as conquistas dos eventos globais listadas abaixo.",
                reward="Rédeas do Protodraco Violeta",
                rewardItem=44177,
                account=true,
                owned=false,
                points=50,
                icon="Interface\\Icons\\achievement_bg_masterofallbgs",
                fraction=0.75,
                criteria={
                    {name="Respeite os mais velhos",need=1},
                    {name="Jardineiro nobre",need=1},
                    {name="Guardião/Protetor da Chama",need=1},
                    {name="Santificado seja o vosso nome",need=1},
                    {name="É o amoooor...",need=1},
                    {name="Pelas criancinhas",need=1},
                    {name="Mestre Cervejeiro",need=1},
                    {name="Ajudante de Papai Inverno",need=1}
                }
            },
            {
                achievement=4602,
                id="a:4602",
                example={
                    tracks={},
                    Lunaris={values={[1]=1,[2]=1,[4]=1,[6]=1,[7]=1,[8]=1,[9]=1,[11]=1,[12]=1,[13]=1,[14]=1,[15]=1},done=false,fraction=0.75},
                    Thalyss={values={[1]=1,[2]=1,[4]=1,[6]=1,[7]=1,[8]=1,[9]=1,[11]=1,[12]=1,[13]=1,[14]=1,[15]=1},done=false,fraction=0.75},
                    Seraphine={values={[1]=1,[2]=1,[4]=1,[6]=1,[7]=1,[8]=1,[9]=1,[11]=1,[12]=1,[13]=1,[14]=1,[15]=1},done=false,fraction=0.75},
                    Kaelthar={values={[1]=1,[2]=1,[4]=1,[6]=1,[7]=1,[8]=1,[9]=1,[11]=1,[12]=1,[13]=1,[14]=1,[15]=1},done=false,fraction=0.75},
                    Mirabel={values={[1]=1,[2]=1,[4]=1,[6]=1,[7]=1,[8]=1,[9]=1,[11]=1,[12]=1,[13]=1,[14]=1,[15]=1},done=false,fraction=0.75},
                    Brontus={values={[1]=1,[2]=1,[4]=1,[6]=1,[7]=1,[8]=1,[9]=1,[11]=1,[12]=1,[13]=1,[14]=1,[15]=1},done=false,fraction=0.75},
                    aurora={values={[1]=1,[2]=1,[4]=1,[6]=1,[7]=1,[8]=1,[9]=1,[11]=1,[12]=1,[13]=1,[14]=1,[15]=1},done=false,fraction=0.75}
                },
                source="Masmorras e Raides",
                category="Masmorras e Raides",
                name="Glória do Aventureiro da Coroa de Gelo (10 jogadores)",
                key="gloria do aventureiro da coroa de gelo (10 jogadores)",
                description="Obter as conquistas de raide de 10 jogadores listadas abaixo.",
                hay="Glória do Aventureiro da Coroa de Gelo (10 jogadores) Masmorras e Raides Obter as conquistas de raide de 10 jogadores listadas abaixo.",
                reward="Rédeas do Conquistador Ninhálgida Ensanguentado",
                account=true,
                owned=false,
                points=25,
                icon="Interface\\Icons\\inv_helmet_74",
                fraction=0.75,
                criteria={
                    {name="Heroico: Invasão da Cidadela (10 jogadores)",need=1},
                    {name="Heroico: Salão Carmesim (10 jogadores)",need=1},
                    {name="Desossado",need=1},
                    {name="Mas que bela nave!",need=1},
                    {name="Baba gósmica",need=1},
                    {name="Asia, náusea e má digestão?",need=1},
                    {name="Vampiro que ladra também morde",need=1},
                    {name="Bofetada nada",need=1},
                    {name="Heroico: Antro da Peste (10 jogadores)",need=1},
                    {name="Heroico: Salões da Asa Gélida (10 jogadores)",need=1},
                    {name="Coração de mãe",need=1},
                    {name="Olha só que bagunça que eu fiz",need=1},
                    {name="Vacina Dúplice",need=1},
                    {name="Fora de Órbita",need=1},
                    {name="Portais da esperança",need=1},
                    {name="Não confie em ninguém com mais de trinta",need=1}
                }
            },
            {
                achievement=4853,
                id="a:4853",
                example={
                    tracks={},
                    Lunaris={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1,[9]=1},done=false,fraction=0.375},
                    Thalyss={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1,[9]=1},done=false,fraction=0.375},
                    Seraphine={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1,[9]=1},done=false,fraction=0.375},
                    Kaelthar={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1,[9]=1},done=false,fraction=0.375},
                    Mirabel={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1,[9]=1},done=false,fraction=0.375},
                    Brontus={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1,[9]=1},done=false,fraction=0.375},
                    aurora={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1,[9]=1},done=false,fraction=0.375}
                },
                source="Masmorras e Raides",
                category="Masmorras e Raides",
                name="Glória do Aventureiro do Cataclismo",
                key="gloria do aventureiro do cataclismo",
                description="Obter as conquistas do raide do Cataclysm listadas abaixo.",
                hay="Glória do Aventureiro do Cataclismo Masmorras e Raides Obter as conquistas do raide do Cataclysm listadas abaixo.",
                reward="Rédeas do Draco do Vento Leste",
                account=true,
                owned=false,
                points=25,
                icon="Interface\\Icons\\inv_helmet_100",
                fraction=0.375,
                criteria={
                    {name="Heroico: Magorja",need=1},
                    {name="Heroico: Maloriak",need=1},
                    {name="Heroico: Khímaron",need=1},
                    {name="Heroico: Halfus Quebra-serpe",need=1},
                    {name="Heroico: Conselho Ascendente",need=1},
                    {name="Heroico: Conclave do Vento",need=1},
                    {name="Ataque do maldito verme",need=1},
                    {name="Calem-se! Calem-se! Calem-se!",need=1},
                    {name="Comportamento aberrante",need=1},
                    {name="A única saída",need=1},
                    {name="Elementar, meu caro monstro",need=1},
                    {name="Fica frio",need=1},
                    {name="Heroico: Consílio dos Golens",need=1},
                    {name="Heroico: Atramedes",need=1},
                    {name="Heroico: Nefarian",need=1},
                    {name="Heroico: Valiona e Theralion",need=1},
                    {name="Heroico: Cho'gall",need=1},
                    {name="Heroico: Al'Akir",need=1},
                    {name="Conquistatron",need=1},
                    {name="Tô vivo, é o que importa",need=1},
                    {name="Mantenha o respeito",need=1},
                    {name="Doublê Drágom",need=1},
                    {name="O abismo também olha para dentro de ti",need=1},
                    {name="Vai pro trono ou não vai?",need=1}
                }
            },
            {
                achievement=6927,
                id="a:6927",
                example={
                    tracks={},
                    Lunaris={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [10]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [22]=1,
                            [23]=1,
                            [24]=1,
                            [25]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1
                        },
                        done=true,
                        fraction=1
                    },
                    Thalyss={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [10]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [22]=1,
                            [23]=1,
                            [24]=1,
                            [25]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1
                        },
                        done=true,
                        fraction=1
                    },
                    Seraphine={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [10]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [22]=1,
                            [23]=1,
                            [24]=1,
                            [25]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1
                        },
                        done=true,
                        fraction=1
                    },
                    Kaelthar={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [10]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [22]=1,
                            [23]=1,
                            [24]=1,
                            [25]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1
                        },
                        done=true,
                        fraction=1
                    },
                    Mirabel={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [10]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [22]=1,
                            [23]=1,
                            [24]=1,
                            [25]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1
                        },
                        done=true,
                        fraction=1
                    },
                    Brontus={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [10]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [22]=1,
                            [23]=1,
                            [24]=1,
                            [25]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1
                        },
                        done=true,
                        fraction=1
                    },
                    aurora={
                        values={
                            [1]=1,
                            [2]=1,
                            [3]=1,
                            [4]=1,
                            [5]=1,
                            [6]=1,
                            [7]=1,
                            [8]=1,
                            [9]=1,
                            [10]=1,
                            [11]=1,
                            [12]=1,
                            [13]=1,
                            [14]=1,
                            [15]=1,
                            [16]=1,
                            [17]=1,
                            [18]=1,
                            [19]=1,
                            [20]=1,
                            [21]=1,
                            [22]=1,
                            [23]=1,
                            [24]=1,
                            [25]=1,
                            [26]=1,
                            [27]=1,
                            [28]=1
                        },
                        done=true,
                        fraction=1
                    }
                },
                source="Masmorras e Raides",
                category="Masmorras e Raides",
                name="Glória do herói de Pandária",
                key="gloria do heroi de pandaria",
                description="Obter as conquistas de masmorra heroica de Pandária listadas abaixo.",
                hay="Glória do herói de Pandária Masmorras e Raides Obter as conquistas de masmorra heroica de Pandária listadas abaixo.",
                reward="Rédeas da Serpente das Nuvens Carmesim",
                account=true,
                owned=true,
                points=25,
                icon="Interface\\Icons\\inv_helmet_mail_panda_b_01",
                fraction=1,
                criteria={
                    {name="Herói das Masmorras de Pandária",need=1},
                    {name="Limpeza geral",need=1},
                    {name="O caça-vermingue",need=1},
                    {name="Como ele foi parar lá em cima?",need=1},
                    {name="Glintrok 'n' Roll",need=1},
                    {name="Querela com Quinteto Quílen",need=1},
                    {name="A solução óbvia",need=1},
                    {name="Homem-bomba",need=1},
                    {name="Sociedade Protetora dos Animais",need=1},
                    {name="Homem em Chamas",need=1},
                    {name="Atenção aos Detalhes",need=1},
                    {name="Sanguinário",need=1},
                    {name="Onde está o suporte aéreo?",need=1},
                    {name="Corra como o vento",need=1},
                    {name="Hidrofobia",need=1},
                    {name="Sementes da Dúvida",need=1},
                    {name="E vai rolar a festa!",need=1},
                    {name="Jornada Herbal de Ling-Ting",need=1},
                    {name="O que acontece se eu apertar esse botão?",need=1},
                    {name="Respeito",need=1},
                    {name="Ódio leva ao sofrimento",need=1},
                    {name="Convocados para morrer",need=1},
                    {name="Roda Punk",need=1},
                    {name="E fiquem mortos!",need=1},
                    {name="Maracujina",need=1},
                    {name="Férias prolongadas",need=1},
                    {name="Devolver ao remetente",need=1},
                    {name="Ciência do ácido polifórmico",need=1}
                }
            },
            {
                achievement=1563,
                id="a:1563",
                example={
                    tracks={},
                    Lunaris={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[8]=1},done=false,fraction=0.6363636363636364},
                    Thalyss={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[8]=1},done=false,fraction=0.6363636363636364},
                    Seraphine={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[8]=1},done=false,fraction=0.6363636363636364},
                    Kaelthar={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[8]=1},done=false,fraction=0.6363636363636364},
                    Mirabel={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[8]=1},done=false,fraction=0.6363636363636364},
                    Brontus={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[8]=1},done=false,fraction=0.6363636363636364},
                    aurora={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[8]=1},done=false,fraction=0.6363636363636364}
                },
                source="Profissões",
                category="Profissões",
                name="Salve o chef!",
                key="salve o chef!",
                description="Obter as conquistas de culinária listadas abaixo.",
                hay="Salve o chef! Profissões Obter as conquistas de culinária listadas abaixo.",
                reward="Chef <Nome>",
                account=true,
                owned=false,
                points=10,
                icon="Interface\\Icons\\achievement_profession_chefhat",
                fraction=0.6363636363636364,
                criteria={
                    {name="Grão-mestre Cozinheiro",need=1},
                    {name="Manteiga no biscoito",need=1},
                    {name="São tantas emoções",need=1},
                    {name="Pão nosso de cada dia",need=1},
                    {name="Sous Chef",need=1},
                    {name="O gourmet de Terralém",need=1},
                    {name="O bolo é real!",need=1},
                    {name="O gourmet de Nortúndria",need=1},
                    {name="O dominador dos bichos",need=1},
                    {name="Jantar impossível",need=1},
                    {name="Lager do Capitão Rumsey",need=1}
                }
            },
            {
                achievement=2336,
                id="a:2336",
                example={
                    tracks={},
                    Lunaris={values={[1]=1,[2]=1,[4]=1},done=false,fraction=0.42857142857142855},
                    Thalyss={values={[1]=1,[2]=1,[3]=1,[4]=1,[5]=1},done=false,fraction=0.7142857142857143},
                    Seraphine={values={[2]=1},done=false,fraction=0.14285714285714285},
                    Kaelthar={values={[2]=1,[4]=1},done=false,fraction=0.2857142857142857},
                    Mirabel={values={},done=false,fraction=0},
                    Brontus={values={[4]=1},done=false,fraction=0.14285714285714285},
                    aurora={values={[1]=1,[2]=1,[4]=1},done=false,fraction=0.42857142857142855}
                },
                source="Reputação",
                category="Reputação",
                name="Dormir não dá reputação",
                key="dormir nao da reputacao",
                description="Elevar sua reputação para Honrado entre os Bucaneiros da Vela Sangrenta e Exaltado na Angra do Butim, Visteterna, Geringontzan, Vila Catraca, Feira de Negraluna e Corvoforte.",
                hay="Dormir não dá reputação Reputação Elevar sua reputação para Honrado entre os Bucaneiros da Vela Sangrenta e Exaltado na Angra do Butim, Visteterna, Geringontzan, Vila Catraca, Feira de Negraluna e Corvoforte.",
                reward="<Nome>, o Insano",
                account=false,
                owned=false,
                points=0,
                icon="Interface\\Icons\\ability_mage_brainfreeze",
                fraction=0.7142857142857143,
                criteria={
                    {name="Honrado: Bucaneiros da Vela Sangrenta",need=1},
                    {name="Exaltado: Angra do Butim",need=1},
                    {name="Exaltado: Visteterna",need=1},
                    {name="Exaltado: Geringontzan",need=1},
                    {name="Exaltado: Vila Catraca",need=1},
                    {name="Exaltado: Feira de Negraluna",need=1},
                    {name="Exaltado: Corvoforte",need=1}
                }
            }
        }
    }
    for _,entry in ipairs(missionAchievements) do
        local id,name,icon,chapters,completed=entry[1],entry[2],entry[3],entry[4],entry[5]
        local criteria,values={},{}
        for i,chapter in ipairs(chapters) do criteria[i]={name=chapter,need=1} end
        for _,i in ipairs(completed) do values[i]=1 end
        local fraction=#completed/#chapters
        local progress={values=values,done=fraction==1,fraction=fraction}
        data.ach[#data.ach+1]={achievement=id,id="a:"..id,example={tracks={},aurora=progress},
            source="Missões",category="Missões",name=name,key=addon.ItemSearch.Fold(name),description="Concluir as histórias indicadas.",
            hay=name.." Missões",reward="",account=true,owned=progress.done,points=10,
            icon=INV_ICON..icon,fraction=fraction,criteria=criteria}
    end
    return data
end
