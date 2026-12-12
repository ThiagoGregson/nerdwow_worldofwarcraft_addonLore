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
    { id = "chat", title = "Chat", icon = "icon_i_mm_chat", side = "left", status = "waiting",
        description = "Aguardando a peça do chat." },
    { id = "bars", title = "Barras de ação 4, 5 e 6", icon = "icon_i_mm_bars", side = "left", status = "waiting",
        description = "Aguardando a peça das barras extras." },
    { id = "about", title = "Sobre o NerdWow", icon = "icon_i_nd_star", side = "left", status = "ready", kind = "about",
        description = "O addon, a marca Nerdistórias e quem desenvolve. Portfólio por QR code." },
    { id = "bags", title = "Bolsas e profissões", icon = "icon_i_ck_bag", side = "right", status = "ready", kind = "bags",
        description = "Abre a bolsa do NerdWow. Botão direito: profissões." },
    { id = "quests", title = "Missões", icon = "icon_i_ck_scroll", side = "right", status = "ready", kind = "click",
        target = "QuestLogMicroButton", binding = { "TOGGLEQUESTLOG" }, description = "Registro de missões e mapa." },
    { id = "collections", title = "Coleções", icon = "icon_i_ck_horse", side = "right", status = "ready", kind = "click",
        target = "CollectionsMicroButton", binding = { "TOGGLECOLLECTIONS" },
        description = "Montarias, mascotes, brinquedos, aparências e acervo." },
    { id = "economy", title = "Personagens e economia", icon = "icon_i_ck_cash", side = "right", status = "waiting",
        description = "Aguardando a peça de personagens e economia." },
    { id = "achievements", title = "Conquistas", icon = "icon_i_mm_ach", side = "right", status = "ready", kind = "click",
        target = "AchievementMicroButton", binding = { "TOGGLEACHIEVEMENT" },
        description = "Conquistas, estatísticas e feitos de armas." },
}
-- Ordem padrão de cada canto (a do mockup, só com os botões prontos).
Corners.DEFAULTS = { left = { "menu", "about" }, right = { "bags", "quests", "collections", "achievements" } }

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
    { id = "quests", title = "Registro de Missões", icon = "icon_i_mm_quest", target = "QuestLogMicroButton",
        binding = { "TOGGLEQUESTLOG" }, description = "Missões em andamento e mapa." },
    { id = "housing", title = "Moradia", icon = "icon_i_mm_house", target = "HousingMicroButton",
        binding = { "TOGGLEHOUSINGDASHBOARD" }, description = "Painel da sua casa e da vizinhança." },
    { id = "guild", title = "Guilda e Comunidades", icon = "icon_i_mm_guild", target = "GuildMicroButton",
        binding = { "TOGGLEGUILDTAB" }, description = "Guilda, comunidades e conversas." },
    { id = "lfg", title = "Localizador de Grupos", icon = "icon_i_mm_lfg", target = "LFDMicroButton",
        binding = { "TOGGLEGROUPFINDER" }, description = "Masmorras, raides, JxJ e grupos pré-formados." },
    { id = "collections", title = "Coleções", icon = "icon_i_mm_coll", target = "CollectionsMicroButton",
        binding = { "TOGGLECOLLECTIONS" }, description = "Montarias, mascotes, brinquedos, aparências e acervo." },
    { id = "journal", title = "Guia de Aventura", icon = "icon_i_mm_ej", target = "EJMicroButton",
        binding = { "TOGGLEENCOUNTERJOURNAL" }, description = "Masmorras, raides, chefes e recompensas." },
    { id = "shop", title = "Loja", icon = "icon_i_mm_shop", target = "StoreMicroButton", binding = {},
        description = "Loja do jogo." },
    { id = "menu", title = "Menu do Jogo", icon = "icon_i_mm_cog", binding = { "TOGGLEGAMEMENU" }, keyOnly = true,
        description = "Opções, atalhos, macros, suporte e sair. Abre pela tecla Esc." },
}
Corners.GROUPS = { { "Personagem", { "character", "professions", "spells", "achievements", "quests" } },
    { "Social", { "guild", "lfg", "housing" } }, { "Descobrir", { "collections", "journal", "shop" } }, { "Sistema", { "menu" } } }
Corners.HINT = "↑ ↓ escolher · Enter abrir · Esc fechar"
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
function Corners.Fold(text)
    if type(text) ~= "string" then return "" end
    return (text:gsub("[\195][\128-\191]", FOLD):lower())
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
-- Devolve "off", "queue", "dungeon" ou "raid" (os estados do mockup).
function Corners.LfgState(modes, raidCategory, inInstance, instanceType)
    local queued, party, raid = false, false, false
    for category, mode in pairs(modes or {}) do
        if mode == "queued" or mode == "proposal" or mode == "rolecheck" or mode == "suspended" then queued = true end
        if mode == "lfgparty" or mode == "abandonedInDungeon" then
            party = true
            if category == raidCategory then raid = true end
        end
    end
    if party and inInstance then
        if raid or instanceType == "raid" then return "raid" end
        return "dungeon"
    end
    if queued then return "queue" end
    return "off"
end
-- Tempo na fila em m:ss (mmss do mockup).
function Corners.Clock(seconds)
    if type(seconds) ~= "number" or seconds ~= seconds or seconds < 0 or seconds == math.huge then seconds = 0 end
    seconds = math.floor(seconds)
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end
Corners.LFG = {
    queue = { title = "Na fila", description = "Procurando grupo." },
    dungeon = { title = "Na masmorra", description = "Grupo do Localizador, dentro da masmorra." },
    raid = { title = "Na raide", description = "Grupo do Localizador de Raides, dentro da raide." },
}

-- Geometria do canto (.corner, .corner-row e .slot de nerdwow.css): botão de 2,02u, espaço de .16u e moldura com
-- padding de .62u, em u da tela (1% da largura da .screen). count: botões no canto (o olho do LFG conta como mais
-- um quando aparece). Devolve largura e altura em u.
Corners.BUTTON, Corners.GAP, Corners.PAD = 2.02, .16, .62
function Corners.Size(count)
    count = math.max(1, count or 1)
    return 2 * Corners.PAD + count * Corners.BUTTON + (count - 1) * Corners.GAP, 2 * Corners.PAD + Corners.BUTTON
end
