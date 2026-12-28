local _, addon = ...
-- Cantos inferiores (Dev/Cantos.md): catálogo dos botões, escolha e ordem por canto, menu do jogo e estado do
-- Localizador de Grupos. Módulo puro: não conhece frames nem o cliente; Integration/Corners.lua desenha.
-- Desenho: Identidade/tela-1-jogo.html (CORNER_BTNS, MICRO, MM_GROUPS e LFG de nerdwow.js).
local Corners = { SLOTS = 5, NONE = "none" }
addon.Corners = Corners

-- Botões dos cantos, na ordem do mockup. status "ready": tem ação real hoje; "waiting": a peça que ele abre ainda
-- não existe (fica registrado, sem botão que não faz nada). kind: o que o clique faz.
--   menu    → menu do jogo do NerdWow;  about → janela Sobre;  bags → bolsa do NerdWow;
--   click   → botão seguro que aciona o micro botão da Blizzard `target` (SecureActionButtonTemplate, type "click").
Corners.BUTTONS = {
    { id = "menu", title = "Menu", icon = "icon_i_mm_menu", side = "left", status = "ready", kind = "menu",
        description = "Personagem, profissões, talentos, conquistas, missões, guilda, coleções e mais." },
    { id = "chat", title = "Chat", icon = "icon_i_mm_chat", side = "left", status = "ready", kind = "chat",
        binding = {"NERDWOW_CHAT"}, description = "Abre ou fecha o chat do NerdWow." },
    { id = "bars", title = "Barras de ação 4, 5 e 6", icon = "icon_i_mm_bars", side = "left", status = "waiting",
        description = "Aguardando a peça das barras extras." },
    { id = "about", title = "Sobre o NerdWow", icon = "icon_i_nd_star", side = "left", status = "ready", kind = "about",
        description = "O addon, a marca Nerdistórias e quem desenvolve. Portfólio por QR code." },
    { id = "bags", title = "Bolsas e profissões", icon = "icon_i_ck_bag", side = "right", status = "ready", kind = "bags",
        description = "Abre a aba Bolsas. Botão direito: Bolsas, Itens e profissões." },
    { id = "quests", title = "Missões", icon = "icon_i_ck_scroll", side = "right", status = "ready", kind = "click",
        target = "QuestLogMicroButton", binding = { "NERDWOW_QUESTS" }, description = "Missões da conta. Clique direito para o registro da Blizzard." },
    { id = "collections", title = "Coleções", icon = "icon_i_ck_horse", side = "right", status = "ready", kind = "click",
        target = "CollectionsMicroButton", binding = { "NERDWOW_COLLECTIONS" },
        description = "Montarias da conta. Clique direito para abrir as Coleções da Blizzard." },
    { id = "economy", title = "Personagens e economia", icon = "icon_i_ck_cash", side = "right", status = "ready",
        kind = "economy", description = "Ouro, moedas, reputações e personagens da conta." },
    { id = "achievements", title = "Conquistas", icon = "icon_i_mm_ach", side = "right", status = "ready", kind = "click",
        target = "AchievementMicroButton", binding = { "TOGGLEACHIEVEMENT" },
        description = "Conquistas, estatísticas e feitos de armas." },
}
-- Ordem padrão de cada canto (a do mockup, só com os botões prontos).
Corners.DEFAULTS = { left = { "menu", "chat", "about" }, right = { "bags", "quests", "collections", "achievements", "economy" } }

local byId = {}
for index, spec in ipairs(Corners.BUTTONS) do spec.order = index; byId[spec.id] = spec end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
function Corners.Button(id) return copy(byId[id]) end
function Corners.Ready(id) return byId[id] ~= nil and byId[id].status == "ready" end
function Corners.Waiting()
    local result = {}
    for _, spec in ipairs(Corners.BUTTONS) do if spec.status == "waiting" then result[#result + 1] = spec.id end end
    return result
end
-- Campo das Configurações de uma posição: cornerLeft1…cornerLeft5, cornerRight1…cornerRight5.
function Corners.Field(side, slot) return "corner" .. (side == "left" and "Left" or "Right") .. slot end
function Corners.Default(side, slot) return Corners.DEFAULTS[side][slot] or Corners.NONE end

-- Primeira versão com memória por perfil: estes botões já podiam ter sido removidos de propósito.
local previouslyReady = { menu=true, about=true, bags=true, quests=true, collections=true, achievements=true }

-- Modifica somente posições livres. Devolve os vistos e os avisos ainda não entregues do perfil.
function Corners.Introduce(values, savedSeen, savedPending)
    if not (type(savedSeen)=="table" and savedSeen.chat) and values.cornerLeft2 == "about"
        and (values.cornerLeft3 == nil or values.cornerLeft3 == Corners.NONE) then
        values.cornerLeft2, values.cornerLeft3 = "chat", "about"
    end
    local seen, pending, present = {}, {}, {}
    local legacy = type(savedSeen) ~= "table"
    for _, spec in ipairs(Corners.BUTTONS) do
        local id = spec.id
        if (legacy and previouslyReady[id]) or (not legacy and savedSeen[id] == true) then seen[id] = true end
        if type(savedPending) == "table" and savedPending[id] == true and spec.status == "ready" then pending[id] = true end
    end
    for _, side in ipairs({"left","right"}) do
        for slot = 1, Corners.SLOTS do
            local id = values[Corners.Field(side, slot)]
            if id and Corners.Ready(id) then present[id] = true end
        end
    end
    local function introduce(id, side)
        if seen[id] or not Corners.Ready(id) then return end
        seen[id] = true
        if present[id] then return end
        local defaultField
        for slot = 1, Corners.SLOTS do
            local key = Corners.Field(side, slot)
            if values[key] == nil and Corners.Default(side, slot) == id then defaultField = key; break end
        end
        for slot = 1, Corners.SLOTS do
            local key = Corners.Field(side, slot)
            if key == defaultField then return end
            if (values[key] or Corners.Default(side, slot)) == Corners.NONE then
                values[key] = id
                if defaultField then values[defaultField] = Corners.NONE end
                return
            end
        end
        pending[id] = true
    end
    for _, side in ipairs({"left","right"}) do
        for _, id in ipairs(Corners.DEFAULTS[side]) do introduce(id, side) end
    end
    for _, spec in ipairs(Corners.BUTTONS) do introduce(spec.id, spec.side) end
    return seen, pending
end
-- Escolhas de uma posição: "Vazio" e todos os botões prontos (qualquer canto).
function Corners.Choices()
    local result = { { value = Corners.NONE, text = "Vazio" } }
    for _, spec in ipairs(Corners.BUTTONS) do
        if spec.status == "ready" then result[#result + 1] = { value = spec.id, text = spec.title } end
    end
    return result
end

-- Botões de cada canto a partir das posições salvas: read(field) devolve o valor de cada posição. Vazio, botão
-- desconhecido ou aguardando são pulados; um botão escolhido duas vezes fica só na primeira (esquerda antes da
-- direita, posição menor antes). Devolve { left = {ids}, right = {ids} }.
function Corners.Resolve(read)
    local seen, result = {}, { left = {}, right = {} }
    for _, side in ipairs({ "left", "right" }) do
        for slot = 1, Corners.SLOTS do
            local id = read(Corners.Field(side, slot))
            if type(id) == "string" and Corners.Ready(id) and not seen[id] then
                seen[id] = true; result[side][#result[side] + 1] = id
            end
        end
    end
    return result
end
function Corners.Same(a, b)
    for _, side in ipairs({ "left", "right" }) do
        if #a[side] ~= #b[side] then return false end
        for index, id in ipairs(a[side]) do if b[side][index] ~= id then return false end end
    end
    return true
end

-- Menu do jogo (MICRO e MM_GROUPS do mockup). target: micro botão da Blizzard que o botão seguro aciona
-- (Blizzard_MicroMenu/Mainline/MainMenuBarMicroButtons.lua, 12.1.7). binding: comandos de Bindings_Standard.xml
-- lidos por GetBindingKey, na ordem (o primeiro com tecla vale). "menu": o Menu do Jogo só abre pela tecla Esc
-- ou pelo próprio botão da Blizzard (o OnClick dele exige o mouse sobre ele; Problemas.md), então o item mostra a
-- tecla e não aciona nada pelo NerdWow.
Corners.MICRO = {
    { id = "character", title = "Personagem", icon = "icon_i_mm_char", target = "CharacterMicroButton",
        binding = { "TOGGLECHARACTER0" }, description = "Equipamento, atributos, reputação e moedas." },
    { id = "professions", title = "Profissões", icon = "icon_i_mm_prof", target = "ProfessionMicroButton",
        binding = { "TOGGLEPROFESSIONBOOK" }, description = "Livro de profissões e receitas." },
    { id = "spells", title = "Talentos e Grimório", icon = "icon_i_mm_spells", target = "PlayerSpellsMicroButton",
        binding = { "TOGGLETALENTS", "TOGGLESPELLBOOK" }, description = "Especialização, talentos e grimório." },
    { id = "achievements", title = "Conquistas", icon = "icon_i_mm_ach", target = "AchievementMicroButton",
        binding = { "TOGGLEACHIEVEMENT" }, description = "Conquistas, estatísticas e feitos de armas." },
    { id = "quests", title = "Missões da Blizzard", icon = "icon_i_mm_quest", target = "QuestLogMicroButton",
        binding = { "TOGGLEQUESTLOG" }, description = "Missões em andamento e mapa." },
    { id = "housing", title = "Moradia", icon = "icon_i_mm_house", target = "HousingMicroButton",
        binding = { "TOGGLEHOUSINGDASHBOARD" }, description = "Painel da sua casa e da vizinhança." },
    { id = "guild", title = "Guilda e Comunidades", icon = "icon_i_mm_guild", target = "GuildMicroButton",
        binding = { "TOGGLEGUILDTAB" }, description = "Guilda, comunidades e conversas." },
    { id = "lfg", title = "Localizador de Grupos", icon = "icon_i_mm_lfg", target = "LFDMicroButton",
        binding = { "TOGGLEGROUPFINDER" }, description = "Masmorras, raides, JxJ e grupos pré-formados." },
    { id = "collections", title = "Coleções da Blizzard", icon = "icon_i_mm_coll", target = "CollectionsMicroButton",
        binding = { "TOGGLECOLLECTIONS" }, description = "Montarias, mascotes, brinquedos, aparências e acervo." },
    { id = "journal", title = "Guia de Aventura", icon = "icon_i_mm_ej", target = "EJMicroButton",
        binding = { "TOGGLEENCOUNTERJOURNAL" }, description = "Masmorras, raides, chefes e recompensas." },
    { id = "shop", title = "Loja", icon = "icon_i_mm_shop", target = "StoreMicroButton", binding = {},
        description = "Loja do jogo." },
    { id = "menu", title = "Menu do Jogo", icon = "icon_i_mm_cog", binding = { "TOGGLEGAMEMENU" }, keyOnly = true,
        description = "Opções, atalhos, macros, suporte e sair. Abre pela tecla Esc." },
    -- 0.25.0: o livro de Configurações do NerdWow (action = "book": linha comum, sem botão seguro, que abre ou fecha o
    -- livro). A tecla vem da ação NERDWOW_ADDON_MENU de Bindings.xml, sem tecla padrão.
    { id = "addon", title = "Menu do Addon Nerdistórias", icon = "icon_i_nd_star", binding = { "NERDWOW_ADDON_MENU" }, action = "book",
        description = "Livro de Configurações do NerdWow: cantos, notificações, temas e mais." },
    { id = "qlog", title = "Missões", icon = byId.quests.icon, binding = { "NERDWOW_QUESTS" },
        action = "qlog", description = "Registro de missões de todos os personagens." },
    { id = "mounts", title = "Coleções", icon = byId.collections.icon, binding = { "NERDWOW_COLLECTIONS" },
        action = "mounts", description = "Montarias da conta e tentativas por personagem." },
    { id = "economy", title = byId.economy.title, icon = byId.economy.icon, binding = { "NERDWOW_ECONOMY" },
        action = "economy", description = byId.economy.description },
    -- 0.58.0 (Dev/Decisões-confirmadas.md, "Atalhos no Menu", 21/12/2026): toda janela do NerdWow tem entrada no Menu, com
    -- ícone, a tecla quando houver (GetBindingKey) e busca. Bolsas usa as teclas do jogo, que abrem a aba Bolsas.
    { id = "nwbags", title = "Bolsas", icon = byId.bags.icon, binding = { "OPENALLBAGS", "TOGGLEBACKPACK" }, action = "bags",
        description = "Bolsas e profissões, aba Bolsas: as bolsas do personagem, também em combate." },
    { id = "nwitems", title = "Itens da conta", icon = "icon_n_search", binding = { "NERDWOW_ACCOUNT_ITEMS" }, action = "items",
        description = "Bolsas e profissões, aba Itens: onde estão os itens de todos os personagens." },
    { id = "nwprof", title = "Profissões da conta", icon = "icon_i_mm_prof", binding = {}, action = "profs",
        description = "Bolsas e profissões, aba Profissões: receitas e reagentes de todos os personagens." },
    { id = "organizer", title = "Organizador dos bancos", icon = "icon_i_vortex", binding = { "NERDWOW_BANK_ORGANIZER" },
        action = "organizer", description = "Categorias, abas e a arrumação do banco, do Bando de Guerra e da guilda." },
    { id = "history", title = "Notificações", icon = "icon_i_bell", binding = {}, action = "history",
        description = "Histórico das notificações desta sessão." },
    { id = "about", title = byId.about.title, icon = byId.about.icon, binding = {}, action = "about",
        description = byId.about.description },
}
Corners.GROUPS = { { "Personagem", { "character", "professions", "spells", "achievements", "quests" } },
    { "NerdWow", { "nwbags", "nwitems", "nwprof", "qlog", "mounts", "economy", "organizer", "history", "about" } },
    { "Social", { "guild", "lfg", "housing" } }, { "Descobrir", { "collections", "journal", "shop" } }, { "Sistema", { "menu", "addon" } } }
-- Rodapé do menu (MM_HINT do mockup: "<b>↑ ↓</b> escolher · <b>Enter</b> abrir · <b>Esc</b> fechar"). A Noto Sans não tem
-- U+2191/U+2193: as setas são ícones (arrowUp/arrowDown do gerador). Hint(arrows, key) monta o texto com as setas e o
-- realce das teclas que a integração fornece; sem eles, devolve a forma só com texto ("Setas escolher · …").
Corners.HINT = { { arrows = true, text = "escolher" }, { key = "Enter", text = "abrir" }, { key = "Esc", text = "fechar" } }
function Corners.Hint(arrows, key)
    key = type(key) == "function" and key or function(name) return name end
    local parts = {}
    for _, part in ipairs(Corners.HINT) do
        local head = part.arrows and (type(arrows) == "string" and arrows or key("Setas")) or key(part.key)
        parts[#parts + 1] = head .. " " .. part.text
    end
    return table.concat(parts, " · ")
end
local microById = {}
for _, spec in ipairs(Corners.MICRO) do microById[spec.id] = spec end
function Corners.Micro(id) return copy(microById[id]) end

-- Busca sem acento e sem caixa (mmNorm do mockup). Só letras latinas do português: o jogo não tem normalize().
local FOLD = { ["á"] = "a", ["à"] = "a", ["â"] = "a", ["ã"] = "a", ["ä"] = "a", ["é"] = "e", ["ê"] = "e", ["è"] = "e",
    ["ë"] = "e", ["í"] = "i", ["ì"] = "i", ["î"] = "i", ["ï"] = "i", ["ó"] = "o", ["ò"] = "o", ["ô"] = "o", ["õ"] = "o",
    ["ö"] = "o", ["ú"] = "u", ["ù"] = "u", ["û"] = "u", ["ü"] = "u", ["ç"] = "c", ["ñ"] = "n",
    ["Á"] = "a", ["À"] = "a", ["Â"] = "a", ["Ã"] = "a", ["Ä"] = "a", ["É"] = "e", ["Ê"] = "e", ["È"] = "e", ["Ë"] = "e",
    ["Í"] = "i", ["Ì"] = "i", ["Î"] = "i", ["Ï"] = "i", ["Ó"] = "o", ["Ò"] = "o", ["Ô"] = "o", ["Õ"] = "o", ["Ö"] = "o",
    ["Ú"] = "u", ["Ù"] = "u", ["Û"] = "u", ["Ü"] = "u", ["Ç"] = "c", ["Ñ"] = "n" }
-- Evita a leitura da tabela de substituições pelo gsub do cliente (taint em õ, 26/12/2026).
local function foldLetter(letter)
    return FOLD[letter]
end
function Corners.Fold(text)
    if type(text) ~= "string" then return "" end
    return (text:gsub("[\195][\128-\191]", foldLetter):lower())
end

-- Lista do menu: grupos na ordem, só itens disponíveis (available(spec) → true), filtrados pela busca (título,
-- descrição e grupo, sem acento). Devolve { {kind="group", title}, {kind="item", spec}, … } sem grupos vazios.
function Corners.MenuList(query, available)
    local needle = Corners.Fold((query or ""):match("^%s*(.-)%s*$"))
    local result = {}
    for _, group in ipairs(Corners.GROUPS) do
        local items = {}
        for _, id in ipairs(group[2]) do
            local spec = microById[id]
            if spec and (not available or available(spec)) then
                local key = Corners.Fold(spec.title .. " " .. spec.description .. " " .. group[1])
                if needle == "" or key:find(needle, 1, true) then items[#items + 1] = copy(spec) end
            end
        end
        if #items > 0 then
            result[#result + 1] = { kind = "group", title = group[1] }
            for _, spec in ipairs(items) do result[#result + 1] = { kind = "item", spec = spec, group = group[1] } end
        end
    end
    return result
end

-- Tecla de um comando (GetBindingKey) no formato do mockup: "SHIFT-P" → "Shift+P", "ESCAPE" → "Esc".
local KEYS = { ESCAPE = "Esc", SPACE = "Espaço", ENTER = "Enter", TAB = "Tab", BACKSPACE = "Backspace" }
local MODS = { SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt", META = "Cmd" }
function Corners.KeyText(key)
    if type(key) ~= "string" or key == "" then return nil end
    local parts = {}
    for part in key:gmatch("[^%-]+") do parts[#parts + 1] = MODS[part] or KEYS[part] or part end
    if key:sub(-1) == "-" then parts[#parts + 1] = "-" end
    return table.concat(parts, "+")
end
function Corners.Key(bindings, getKey)
    if type(getKey) ~= "function" or type(bindings) ~= "table" then return nil end
    for _, command in ipairs(bindings) do
        local key = getKey(command)
        if type(key) == "string" and key ~= "" then return Corners.KeyText(key) end
    end
end

-- Localizador de Grupos (QueueStatusButton): estado do olho a partir dos dados reais. modes = { [categoria] = modo
-- de GetLFGMode }, raid = categoria de raide (LE_LFG_CATEGORY_RF) e inInstance/instanceType de IsInInstance.
-- Devolve "off", "queue", "dungeon" ou "raid" (os estados do mockup). otherQueued (0.24.3): há fila de campo de
-- batalha, JxJ mundial ou batalha de mascotes (o olho da Blizzard também aparece para elas).
function Corners.LfgState(modes, raidCategory, inInstance, instanceType, otherQueued)
    local queued, party, raid = false, false, false
    for category, mode in pairs(modes or {}) do
        if mode == "queued" or mode == "proposal" or mode == "rolecheck" or mode == "suspended" then queued = true end
        if mode == "lfgparty" or mode == "abandonedInDungeon" then
            party = true
            if category == raidCategory then raid = true end
        end
    end
    -- 0.23.1: o grupo do Localizador conta também fora da instância (como o olho da Blizzard), para o menu oferecer
    -- "Teleportar para a masmorra" depois de sair dela.
    if party then
        if raid or (inInstance and instanceType == "raid") then return "raid" end
        return "dungeon"
    end
    if queued or otherQueued == true then return "queue" end
    return "off"
end
-- Tempos do olho (0.24.3), como QueueStatusEntry_SetFullDisplay e AddQueuedTimeToEntry
-- (Blizzard_QueueStatusFrame/Mainline/QueueStatusFrame.lua, 12.1.7.71423):
--   * "Tempo médio de espera" (LFG_STATISTIC_AVERAGE_WAIT com SecondsToTime(espera, false, false, 1)) só quando o jogo
--     tem estimativa (espera > 0); sem estimativa a Blizzard esconde a linha, e aqui também;
--   * "Tempo na fila" (TIME_IN_QUEUE com SecondsToTime(decorrido)); abaixo de 60 s, ou sem o início, LESS_THAN_ONE_MINUTE.
-- queues = { { title, since = GetTime() do início, wait = segundos estimados } … }; now = GetTime();
-- text = { average, inQueue, lessMinute, duration = function(segundos, curto) → texto }.
-- Devolve { { title, average = texto ou nil, inQueue = texto } … }, na ordem recebida.
function Corners.LfgTimes(queues, now, text)
    local list = {}
    if type(text) ~= "table" or type(text.duration) ~= "function" then return list end
    local function format(pattern, value)
        local ok, result = pcall(string.format, pattern, value)
        return ok and result or tostring(value)
    end
    for _, queue in ipairs(type(queues) == "table" and queues or {}) do
        if type(queue) == "table" then
            local entry = { title = type(queue.title) == "string" and queue.title ~= "" and queue.title or nil }
            local wait = queue.wait
            if type(wait) == "number" and wait == wait and wait > 0 and wait < math.huge then
                entry.average = format(text.average, text.duration(wait, true))
            end
            local spent = text.lessMinute
            if type(queue.since) == "number" and type(now) == "number" then
                local elapsed = now - queue.since
                if elapsed == elapsed and elapsed >= 60 and elapsed < math.huge then spent = text.duration(elapsed, false) end
            end
            entry.inQueue = format(text.inQueue, spent)
            list[#list + 1] = entry
        end
    end
    return list
end
-- Ações do olho (0.23.1), as mesmas condições de QueueStatusDropdown_AddLFGButtons e de
-- QueueStatusButtonMixin:ShowContextMenu (Blizzard_QueueStatusFrame/Mainline/QueueStatusFrame.lua, 12.1.7.71423).
-- info = { exitSpell, partyLFG, canTeleport, inBattlefield, inDungeon, backfill,
--          categories = { { category, mode, submode, active } … } }
-- Devolve { { title, action, arg, disabled } … }; action é o nome da função do jogo (nenhuma é protegida).
function Corners.LfgActions(info)
    info = type(info) == "table" and info or {}
    local list, seen = {}, {}
    local function add(title, action, arg, disabled)
        local key = action .. ":" .. tostring(arg)
        if seen[key] then return end
        seen[key] = true
        list[#list + 1] = { title = title, action = action, arg = arg, disabled = disabled == true }
    end
    if info.exitSpell then add("Sair da instância", "LeaveInstanceBySpell"); return list end
    for _, entry in ipairs(info.categories or {}) do
        local mode, submode = entry.mode, entry.submode
        if type(mode) == "string" and submode ~= "noteleport" then
            if entry.active and info.partyLFG then
                if info.canTeleport and not info.inBattlefield then
                    if info.inDungeon then add("Teleportar para fora", "LFGTeleport", true)
                    else add("Teleportar para a masmorra", "LFGTeleport", false) end
                end
                if not info.inBattlefield then add("Sair do grupo", "ConfirmOrLeaveParty") end
            end
            local backfill = entry.active and info.backfill
            if (mode == "queued" or mode == "suspended") and not backfill then
                add("Sair da fila", "LeaveLFG", entry.category, submode ~= "empowered")
            end
        end
    end
    return list
end
-- Tempo na fila em m:ss (mmss do mockup).
function Corners.Clock(seconds)
    if type(seconds) ~= "number" or seconds ~= seconds or seconds < 0 or seconds == math.huge then seconds = 0 end
    seconds = math.floor(seconds)
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end
Corners.LFG = {
    queue = { title = "Na fila", description = "Procurando grupo." },
    dungeon = { title = "Na masmorra", description = "Grupo do Localizador." },
    raid = { title = "Na raide", description = "Grupo do Localizador de Raides." },
}

-- Desvio de áreas ocupadas (0.23.1): o chat da Blizzard (ChatFrame1, a caixa de digitação e as abas), as barras da base
-- e o próprio canto. Retângulos { left, top, width, height } em unidades de UI, origem no canto superior esquerdo.
function Corners.Overlap(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return 0 end
    local w = math.min(a.left + a.width, b.left + b.width) - math.max(a.left, b.left)
    local h = math.min(a.top + a.height, b.top + b.height) - math.max(a.top, b.top)
    if w <= 0 or h <= 0 then return 0 end
    return w * h
end
-- Mantém o retângulo dentro da tela (screen = { width, height }), a `margin` das bordas.
function Corners.Clamp(rect, screen, margin)
    margin = margin or 0
    local left = math.max(margin, math.min(screen.width - margin - rect.width, rect.left))
    local top = math.max(margin, math.min(screen.height - margin - rect.height, rect.top))
    return { left = left, top = top, width = rect.width, height = rect.height, side = rect.side }
end
-- Escolhe, entre os candidatos em ordem de preferência, o primeiro (depois de mantido na tela) que cobre a menor área
-- dos obstáculos. Devolve o retângulo, a posição dele na lista e a área coberta (0 = lugar livre).
function Corners.Pick(candidates, obstacles, screen, margin, priority)
    local best, index, cost
    for position, candidate in ipairs(candidates or {}) do
        local rect = Corners.Clamp(candidate, screen, margin)
        local covered = 0
        for _, obstacle in ipairs(obstacles or {}) do covered = covered + Corners.Overlap(rect, obstacle) end
        if priority and Corners.Overlap(rect,priority)>0 then covered=covered+screen.width*screen.height end
        if not cost or covered < cost - 1e-6 then best, index, cost = rect, position, covered end
        if covered <= 1e-6 then break end
    end
    return best, index, cost or 0
end
-- União de retângulos (a área do chat: mensagens, caixa de digitação e abas), ou nil sem nenhum.
function Corners.Union(rects)
    local left, top, right, bottom
    for _, r in ipairs(rects or {}) do
        left = math.min(left or r.left, r.left); top = math.min(top or r.top, r.top)
        right = math.max(right or r.left + r.width, r.left + r.width); bottom = math.max(bottom or r.top + r.height, r.top + r.height)
    end
    if not left then return nil end
    return { left = left, top = top, width = right - left, height = bottom - top }
end
-- Lugares de um canto (base = lugar padrão do mockup): o padrão; ao lado do chat, na mesma linha (para o centro da
-- tela); acima do chat, na mesma borda. side: "left" ou "right"; chat: união da área do chat ou nil; gap em u de UI.
function Corners.CornerCandidates(base, side, chat, gap)
    local result = { base }
    if chat then
        local x = side == "left" and chat.left + chat.width + gap or chat.left - gap - base.width
        result[#result + 1] = { left = x, top = base.top, width = base.width, height = base.height }
        result[#result + 1] = { left = base.left, top = chat.top - gap - base.height, width = base.width, height = base.height }
    end
    return result
end
-- Lugares de um menu ou janela de w×h aberto por `opener` (retângulo do botão ou do canto) do lado `side`: acima,
-- alinhado à borda do canto (como o mockup); ao lado, para o centro da tela; ao lado do chat; abaixo.
function Corners.PopupCandidates(w, h, opener, side, chat, gap)
    local left = side == "right" and opener.left + opener.width - w or opener.left
    local bottom = opener.top + opener.height
    local result = {
        { left = left, top = opener.top - gap - h, width = w, height = h, side = "above" },
        { left = side == "right" and opener.left - gap - w or opener.left + opener.width + gap, top = bottom - h, width = w, height = h, side = "beside" },
    }
    if chat then
        result[#result + 1] = { left = side == "right" and chat.left - gap - w or chat.left + chat.width + gap, top = bottom - h,
            width = w, height = h, side = "chat" }
    end
    result[#result + 1] = { left = left, top = bottom + gap, width = w, height = h, side = "below" }
    return result
end

function Corners.AddPopupGaps(candidates,obstacles,w,h,gap)
    local xs,ys={},{}
    for _,r in ipairs(candidates) do xs[#xs+1]=r.left; ys[#ys+1]=r.top end
    for _,r in ipairs(obstacles) do
        xs[#xs+1]=r.left-gap-w; xs[#xs+1]=r.left+r.width+gap
        ys[#ys+1]=r.top-gap-h; ys[#ys+1]=r.top+r.height+gap
    end
    for _,x in ipairs(xs) do
        for _,y in ipairs(ys) do
            candidates[#candidates+1]={left=x,top=y,width=w,height=h,side="free"}
        end
    end
end

-- Geometria do canto (.corner, .corner-row e .slot de nerdwow.css): botão de 2,02u, espaço de .16u e moldura com
-- padding de .62u, em u da tela (1% da largura da .screen). count: botões no canto (o olho do LFG conta como mais
-- um quando aparece). Devolve largura e altura em u.
Corners.BUTTON, Corners.GAP, Corners.PAD = 2.02, .16, .62
function Corners.Size(count)
    count = math.max(1, count or 1)
    return 2 * Corners.PAD + count * Corners.BUTTON + (count - 1) * Corners.GAP, 2 * Corners.PAD + Corners.BUTTON
end
