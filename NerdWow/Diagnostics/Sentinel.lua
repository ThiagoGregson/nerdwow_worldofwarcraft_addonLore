local _, addon = ...
-- Sentinela passivo (0.20.0): observa no jogo real, sem agir, os casos que o autoteste não alcança (combate,
-- NPC reais, instância, comércio) e grava o resultado na raiz NerdWow_SelfTest, campo aditivo sentinel, sem
-- mudar o esquema 1. Lua puro: hora, versão, cena e evidência chegam por parâmetro. Nunca recebe nome de
-- jogador, texto de chat nem nome de NPC: a evidência é feita só de códigos, contagens e nomes de função.
-- 0.31.0: MAX_EVIDENCE 4 -> 6. A organização dos bancos grava 6 linhas (resultado, ritmo, códigos, bloqueios, erros de Lua e
-- as contas das categorias); com 4, a linha dos erros de Lua se perdia desde a 0.30.0.
local Sentinel = { MAX_TEXT = 160, MAX_EVIDENCE = 6, MAX_GUILD_READ_EVIDENCE = 10, MAX_SCENE = 32 }
addon.Sentinel = Sentinel
-- Casos na ordem do relatório. retest: linha correspondente de Problemas/Retestes-no-Retail.md.
Sentinel.CASES = {
    { id = "combat_dialog", title = "Combate com conversa, missão ou comércio abertos" },
    { id = "combat_native", title = "Nova abertura de conversa, missão ou comércio em combate fica nativa" },
    { id = "bag_combat", title = "Bolsa do NerdWow em combate" },
    { id = "sync_combat", title = "Sincronizar recusado em combate" },
    { id = "buyback", title = "Recompra pelo pergaminho (MERCHANT_BUYBACK)" },
    { id = "quest_board", title = "Missão de cartaz" },
    { id = "quest_repeated", title = "Objetivo repetido aparece uma vez" },
    { id = "secret_capture", title = "Captura em instância com valores secretos" },
    { id = "sort_bags", title = "Organizar (SortBags)" },
    -- 0.23.0: janelas da Blizzard abertas pelos botões seguros dos cantos e do menu do jogo.
    { id = "corner_window", title = "Janela da Blizzard aberta pelos cantos fora de combate" },
    { id = "corner_combat", title = "Janela da Blizzard aberta pelos cantos em combate" },
    -- 0.23.1: teleportar e sair pelo olho do Localizador do NerdWow.
    { id = "lfg_action", title = "Teleportar ou sair pelo olho do Localizador" },
    -- 0.24.0: primeiro aviso real de cada tipo de notificação por versão (só o tipo e o resultado) e ações dos cartões.
    { id = "ntf_talk", title = "Notificação real: Conversa" },
    { id = "ntf_whisper", title = "Notificação real: Sussurro" },
    { id = "ntf_quest", title = "Notificação real: Missão aceita" },
    { id = "ntf_done", title = "Notificação real: Missão concluída" },
    { id = "ntf_explore", title = "Notificação real: Local descoberto" },
    { id = "ntf_loot", title = "Notificação real: Item" },
    { id = "ntf_ach", title = "Notificação real: Conquista obtida" },
    { id = "ntf_invite", title = "Notificação real: Convite" },
    { id = "ntf_order", title = "Notificação real: Pedido de criação" },
    { id = "ntf_level", title = "Notificação real: Nível" },
    { id = "ntf_rep", title = "Notificação real: Reputação" },
    { id = "ntf_action", title = "Ação de um cartão de notificação" },
    -- 0.26.1: caso genérico. Todo ADDON_ACTION_BLOCKED ou ADDON_ACTION_FORBIDDEN atribuído ao NerdWow, a qualquer
    -- momento (também com o sentinela desligado e durante o autoteste): só reprovações, com a função, a cena aproximada,
    -- as linhas do NerdWow na pilha do aviso e a versão. Na 0.26.0 o bloqueio do MINIMAP_PING passou sem registro.
    { id = "addon_blocked", title = "Ação bloqueada ou proibida atribuída ao NerdWow" },
    -- 0.27.0: primeira foto real de cada lugar do inventário da conta por versão (contagens e custo, sem nomes).
    { id = "inv_bags", title = "Inventário da conta: foto real das bolsas" },
    { id = "inv_bank", title = "Inventário da conta: foto real do banco do personagem" },
    { id = "inv_warband", title = "Inventário da conta: foto real do banco do Bando de Guerra" },
    { id = "inv_guild", title = "Inventário da conta: foto real do banco da guilda" },
    -- 0.28.0: abertura do banco da guilda sem nenhuma aba gravada (com o motivo) e primeira execução real da organização
    -- dos bancos por tipo de banco (movimentos feitos, falhas, bloqueios e tempo; sem nomes).
    { id = "inv_guild_empty", title = "Inventário da conta: banco da guilda aberto sem nenhuma aba gravada" },
    { id = "org_carry", title = "Levar para a guilda: pegar e guardar" },
    { id = "guild_read", title = "Consultas da leitura guiada da guilda" },
    { id = "bank_proof", title = "Autoteste dos bancos no jogo" },
    { id = "bank_proof_bank", title = "Autoteste do banco do personagem" },
    { id = "bank_proof_warband", title = "Autoteste do Bando de Guerra" },
    { id = "bank_proof_guild", title = "Autoteste do banco da guilda" },
    { id = "org_bank", title = "Organizar os bancos: execução real no banco do personagem" },
    { id = "org_warband", title = "Organizar os bancos: execução real no banco do Bando de Guerra" },
    { id = "org_guild", title = "Organizar os bancos: execução real no banco da guilda" },
    -- 0.29.0: prova da ausência de taint na primeira aplicação real do nome e do ícone do grupo às abas da Blizzard.
    { id = "org_tablook", title = "Organizar os bancos: nome e ícone do grupo aplicados às abas da Blizzard" },
    -- 0.32.0: a janela do banco da guilda da Blizzard mostra os itens que o NerdWow leu na aba dela (nenhuma consulta do
    -- NerdWow deixa a janela vazia).
    -- 0.33.0: tabela de coleta aprendida só depois de uma magia de coleta (prova da regra pelo nome da magia).
    { id = "org_gather", title = "Organizar os bancos: tabela de coleta aprendida depois de uma magia de coleta" },
    { id = "guild_window", title = "Banco da guilda: a janela da Blizzard mostra os itens depois das leituras do NerdWow" },
}
local KNOWN = {}
for _, case in ipairs(Sentinel.CASES) do KNOWN[case.id] = true end
local SAFE_INTEGER = 9007199254740991

local function text(value, limit)
    if type(value) ~= "string" then return nil end
    if #value <= limit then return value end
    local stop = limit
    while stop > 0 and value:byte(stop + 1) and value:byte(stop + 1) >= 128 and value:byte(stop + 1) < 192 do stop = stop - 1 end
    return value:sub(1, stop)
end
local function count(value)
    return type(value) == "number" and value >= 0 and value <= SAFE_INTEGER and value == math.floor(value)
end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
local function bump(value) return math.min(SAFE_INTEGER, (count(value) and value or 0) + 1) end

-- root: a raiz NerdWow_SelfTest já validada. Campo sentinel inválido é preservado sem escrita.
function Sentinel.Open(root)
    if type(root) ~= "table" then return nil, "invalid_root" end
    local data = root.sentinel
    if data ~= nil and (type(data) ~= "table" or data.cases ~= nil and type(data.cases) ~= "table"
        or data.perf ~= nil and type(data.perf) ~= "table") then
        return nil, "invalid_sentinel"
    end
    local h = {}
    local function ensure()
        root.sentinel = root.sentinel or {}
        root.sentinel.cases = root.sentinel.cases or {}
        return root.sentinel
    end
    -- input = { passed, version, at, scene, evidence = { texto, ... }, shot } (shot: só registros até a 0.24.0; desde a 0.24.1 o sentinela não tira print)
    function h.Record(id, input)
        if not KNOWN[id] or type(input) ~= "table" or type(input.passed) ~= "boolean" then return false end
        local cases = ensure().cases
        local case = type(cases[id]) == "table" and cases[id] or {}
        local evidence = {}
        local limit = id=="guild_read" and Sentinel.MAX_GUILD_READ_EVIDENCE or Sentinel.MAX_EVIDENCE
        for index, item in ipairs(type(input.evidence) == "table" and input.evidence or {}) do
            if index > limit then break end
            evidence[#evidence + 1] = text(item, Sentinel.MAX_TEXT)
        end
        local entry = { status = input.passed and "passed" or "failed", version = text(input.version, 32),
            at = count(input.at) and input.at or nil, scene = text(input.scene, Sentinel.MAX_SCENE), evidence = evidence,
            shot = text(input.shot, 16) }
        case.last = entry
        case.passed = input.passed and bump(case.passed) or (count(case.passed) and case.passed or 0)
        case.failed = input.passed and (count(case.failed) and case.failed or 0) or bump(case.failed)
        -- Uma reprovação continua visível depois de aprovações seguintes.
        if not input.passed then case.lastFailure = copy(entry) end
        cases[id] = case
        return true
    end
    -- Custo do tratamento de eventos, em milissegundos, por versão (medido no cliente com debugprofilestop).
    function h.Perf(version, events, total, max)
        if not count(events) or type(total) ~= "number" or type(max) ~= "number" or total < 0 or max < 0 then return false end
        local data = ensure()
        data.perf = { version = text(version, 32), events = events, totalMs = total, maxMs = max }
        return true
    end
    function h.Cases() return copy(root.sentinel and root.sentinel.cases or {}) end
    function h.ReadPerf() return copy(root.sentinel and root.sentinel.perf) end
    function h.Clear() root.sentinel = nil end
    return h
end
