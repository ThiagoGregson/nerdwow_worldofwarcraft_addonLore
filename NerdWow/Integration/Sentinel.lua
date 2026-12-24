local addonName, addon = ...
-- Sentinela passivo (0.20.0). Observa o jogo real e grava aprovado ou reprovado, com evidência, nos casos que o
-- autoteste não alcança: combate com diálogo aberto, abertura em combate, bolsa em combate, Sincronizar em
-- combate, recompra, cartaz, objetivo repetido, captura em instância e Organizar.
-- Regras: só observa. Não cria, não move nem mostra frame (nem fora de combate); não chama ação de jogo; não
-- grava no diário; não guarda nome de jogador, nome de NPC nem texto de chat (a evidência é feita de códigos,
-- contagens, nomes de evento e de função). Os eventos chegam pelo receptor do Bootstrap (SentinelAPI.Handle).
-- Ligado por padrão; a opção "Sentinela passivo" do capítulo Avançado desliga. Parado durante o autoteste.
-- Exceção (0.26.1): o caso addon_blocked grava todo bloqueio atribuído ao NerdWow sempre, com a opção desligada e
-- durante o autoteste também; é diagnóstico do próprio addon, sem dado de outro jogador.
local API = {}
addon.SentinelAPI = API
API.EVENTS = { "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "BAG_UPDATE_DELAYED" }
-- Prazo da medida depois do gatilho, em segundos (o combate e a abertura nativa se acomodam em um quadro).
API.SETTLE = 1
API.SORT_WINDOW = 2
local HUD_DIALOG = { "GossipFrame", "QuestFrame", "MerchantFrame" }
-- Falha da própria captura (exceção ao gravar no diário); recusas comuns e avisos esperados não reprovam.
local CAPTURE_ERROR = "capture_error"
local SECRET = { secret_value = true, identity_restricted = true, line_restricted = true, restricted_interface = true }
local OPENINGS = { GOSSIP_SHOW = "conversa", QUEST_GREETING = "conversa", QUEST_DETAIL = "missao", QUEST_PROGRESS = "missao",
    QUEST_COMPLETE = "missao", MERCHANT_SHOW = "vendedor" }

local deps
local blocked = {}          -- ações bloqueadas atribuídas ao NerdWow: { at, event, fn }
local faults = 0            -- erros de interface do NerdWow registrados pelo diagnóstico
local lastFault
local combat                -- estado do combate em curso
local syncRefusals = 0
local sortWindow
local perf = { events = 0, total = 0, max = 0 }

local function global(name) return rawget(_G, name) end
local function plain(value)
    if type(issecretvalue) == "function" and issecretvalue(value) then return nil end
    return value
end
local function call(object, method, ...)
    if type(object) ~= "table" then return nil end
    local fn = object[method]
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, object, ...)
    if not ok then return nil end
    return plain(a), plain(b)
end
local function clock()
    local fn = global("GetTime")
    local ok, value = pcall(fn or function() return 0 end)
    return ok and type(plain(value)) == "number" and value or 0
end
local function now()
    local fn = global("GetServerTime")
    local ok, value = pcall(fn or function() return nil end)
    return ok and plain(value) or nil
end
local function inCombat()
    local fn = global("InCombatLockdown")
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(fn)
    return ok and plain(value) == true
end
local function instance()
    local fn = global("IsInInstance")
    if type(fn) ~= "function" then return nil end
    local ok, inside, kind = pcall(fn)
    if ok and plain(inside) == true then return plain(kind) or "instância" end
end
local function after(delay, callback)
    local timer = global("C_Timer")
    if type(timer) == "table" and type(timer.After) == "function" then timer.After(delay, callback) end
end
local function enabled()
    if not deps or not deps.Enabled() then return false end
    return not (addon.SelfTestAPI and addon.SelfTestAPI.Running())
end
local function nativeShown()
    for _, name in ipairs(HUD_DIALOG) do
        if call(global(name), "IsVisible") == true then return name end
    end
end
local function surfaceShown()
    local surface = addon.ConversationView and addon.ConversationView.Surface and addon.ConversationView.Surface()
    return surface ~= nil and surface.shown == true
end
local function bagShown()
    local surface = addon.BagWindow and addon.BagWindow.Surface and addon.BagWindow.Surface()
    return surface ~= nil and surface.shown == true
end
local function blockedSince(mark)
    local list = {}
    for index = mark + 1, #blocked do list[#list + 1] = blocked[index].event .. " " .. blocked[index].fn end
    return list
end

-- 0.24.1: o sentinela não tira print. Ele observa situações reais, e a tela inteira pode mostrar nome ou fala de
-- outro jogador (chat, placas de nome, quadros de grupo e raide, cartões de sussurro e convite, janelas de guilda e do
-- Localizador). Cada caso grava só a evidência em texto, sem nomes nem falas. Prints automáticos ficam com o
-- autoteste, que usa dados fictícios (Dev/Decisões-confirmadas.md).
local function record(id, passed, scene, evidence)
    local store = deps and deps.Store()
    if not store then return false end
    return store.Record(id, { passed = passed, version = deps.Version(), at = now(), scene = scene, evidence = evidence })
end

-- Casos ---------------------------------------------------------------------------------------
local function evaluateCombatDialog(state)
    local effects = deps.Effects()
    local restored = effects == nil or effects.Restored == nil or effects.Restored() == true
    local shield = {}
    for index, part in ipairs(effects and effects.ShieldParts and effects.ShieldParts() or {}) do
        if call(part, "IsVisible") == true then shield[#shield + 1] = tostring(index) end
    end
    local open = deps.Dialog() ~= nil
    local native = nativeShown()
    local usable = not open or surfaceShown() or native ~= nil
    local errors = blockedSince(state.mark)
    local newFaults = faults - state.faults
    local passed = restored and #shield == 0 and usable and #errors == 0 and newFaults == 0
    record("combat_dialog", passed, state.scene, {
        string.format("HUD e câmera %s; escudo visível: %s", restored and "restaurados" or "NÃO restaurados", #shield == 0 and "não" or table.concat(shield, ",")),
        open and string.format("diálogo %s", surfaceShown() and "do NerdWow visível" or native and ("nativo visível (" .. native .. ")") or "SEM janela visível")
            or "diálogo fechado antes da medida",
        #errors == 0 and "nenhuma ação bloqueada" or ("bloqueado: " .. table.concat(errors, "; ")),
        newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault)) })
end

local function evaluateNativeOpening(event, scene, mark, faultMark)
    if deps.Dialog() == nil and not nativeShown() then return end -- fechado antes da medida: não observado
    local native = nativeShown()
    local errors = blockedSince(mark)
    local newFaults = faults - faultMark
    local passed = native ~= nil and not surfaceShown() and #errors == 0 and newFaults == 0
    record("combat_native", passed, scene, {
        event .. " em combate",
        native and ("janela nativa visível (" .. native .. ")") or "nenhuma janela nativa visível",
        surfaceShown() and "janela do NerdWow aberta em combate" or "NerdWow não abriu",
        #errors == 0 and newFaults == 0 and "nenhum bloqueio nem erro" or string.format("bloqueios %d; erros %d", #errors, newFaults) })
end

local function combatStarted()
    combat = { at = clock(), mark = #blocked, faults = faults, bag = bagShown(), sortRefused = 0, bagUpdates = 0 }
    local dialog = deps.Dialog()
    if dialog then
        local state = { mark = combat.mark, faults = faults, scene = dialog }
        addon.Performance.Timer("Sentinel.After",after,API.SETTLE, function() if enabled() then evaluateCombatDialog(state) end end)
    end
end

local function combatEnded()
    local state = combat
    combat = nil
    if not state then return end
    state.bag = state.bag or bagShown()
    if state.bag then
        local errors = blockedSince(state.mark)
        local newFaults = faults - state.faults
        record("bag_combat", #errors == 0 and newFaults == 0, "bolsa", {
            string.format("bolsa do NerdWow aberta no combate de %.0f s", clock() - state.at),
            string.format("%d atualizações de bolsa no combate", state.bagUpdates),
            #errors == 0 and "nenhuma ação bloqueada" or ("bloqueado: " .. table.concat(errors, "; ")),
            state.sortRefused > 0 and string.format("Organizar recusado %d vez(es) em combate", state.sortRefused)
                or (newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault))) })
    end
    if syncRefusals > 0 then
        local refused = syncRefusals
        -- Dois segundos depois do combate a sessão continua: nada recarregou sozinho.
        addon.Performance.Timer("Sentinel.After2",after,2, function()
            if enabled() then
                record("sync_combat", true, "sincronizar", { string.format("%d recusa(s) em combate", refused),
                    "a sessão continuou depois do combate: nada recarregou sozinho" })
            end
        end)
        syncRefusals = 0
    end
end

-- Contrato ------------------------------------------------------------------------------------
-- options = { Store() → handle de Sentinel ou nil, Enabled() → booleano, Version() → texto,
--   Effects() → efeitos (Restored, ShieldParts) ou nil, Dialog() → "conversa" | "missao" | "vendedor" | nil }
function API.Initialize(options) deps = options end

-- 0.26.1: caso genérico addon_blocked. Cena aproximada: o que estava aberto ou acontecendo no instante do aviso.
local entered = false
local function openNow()
    local parts = {}
    if addon.SelfTestAPI and addon.SelfTestAPI.Running() then parts[#parts + 1] = "autoteste" end
    if not entered then parts[#parts + 1] = "entrada no jogo" end
    local dialog = deps and deps.Dialog and deps.Dialog()
    if dialog then parts[#parts + 1] = dialog end
    if surfaceShown() then parts[#parts + 1] = "conversa do NerdWow" end
    if bagShown() then parts[#parts + 1] = "bolsa" end
    if inCombat() then parts[#parts + 1] = "combate" end
    local where = instance()
    if where then parts[#parts + 1] = "instância (" .. tostring(where) .. ")" end
    if #parts == 0 then parts[1] = "mundo" end
    return parts
end
-- Linhas arquivo:linha do NerdWow na pilha do aviso (sem as do próprio sentinela). Quando o jogo entrega o aviso dentro
-- da chamada barrada, a linha que a fez aparece aqui; quando entrega depois, só o receptor de eventos.
local function origin()
    local stack = global("debugstack")
    if type(stack) ~= "function" then return nil end
    local ok, text = pcall(stack, 2, 24, 0)
    if not ok or type(text) ~= "string" then return nil end
    local list, seen = {}, {}
    for path, line in text:gmatch("AddOns[\\/]NerdWow[\\/]([%w_/\\]+%.lua)%]?:(%d+)") do
        local item = path:gsub("\\", "/") .. ":" .. line
        if not path:find("Sentinel%.lua$") and not seen[item] then seen[item] = true; list[#list + 1] = item end
        if #list >= 5 then break end
    end
    return #list > 0 and table.concat(list, ", ") or nil
end
local function noteBlocked(event, fn)
    local store = deps and deps.Store and deps.Store()
    if not store then return end
    local parts = openNow()
    local where = origin()
    store.Record("addon_blocked", { passed = false, version = deps.Version(), at = now(), scene = parts[1], evidence = {
        event .. ": " .. (fn ~= "" and fn or "função não informada pelo jogo"),
        "aberto: " .. table.concat(parts, ", "),
        where and ("pilha do NerdWow no aviso: " .. where) or "pilha do aviso sem linha do NerdWow",
        "versão " .. tostring(deps.Version()) .. (inCombat() and "; em combate" or "; fora de combate") } })
end

function API.Handle(event, a, b)
    if event == "PLAYER_ENTERING_WORLD" then entered = true end
    -- Bloqueio do NerdWow: sempre gravado (addon_blocked), mesmo desligado e durante o autoteste.
    if (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and plain(a) == addonName then
        local fn = type(plain(b)) == "string" and plain(b):sub(1, 48) or ""
        blocked[#blocked + 1] = { at = clock(), event = event, fn = fn ~= "" and fn or "?" }
        if #blocked > 40 then table.remove(blocked, 1); if combat then combat.mark = math.max(0, combat.mark - 1) end end
        if deps then pcall(noteBlocked, event, fn) end
    end
    if not enabled() then return end
    local started = global("debugprofilestop")
    local t0 = type(started) == "function" and started() or nil
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        -- já tratado acima
    elseif event == "PLAYER_REGEN_DISABLED" then combatStarted()
    elseif event == "PLAYER_REGEN_ENABLED" then combatEnded()
    elseif event == "BAG_UPDATE_DELAYED" then
        if combat then combat.bagUpdates = combat.bagUpdates + 1; combat.bag = combat.bag or bagShown() end
        if sortWindow then sortWindow.updates = sortWindow.updates + 1 end
    elseif OPENINGS[event] and inCombat() then
        local mark, faultMark, scene = #blocked, faults, OPENINGS[event]
        addon.Performance.Timer("Sentinel.After3",after,API.SETTLE, function() if enabled() then evaluateNativeOpening(event, scene, mark, faultMark) end end)
    elseif event == "PLAYER_LOGOUT" then
        local store = deps.Store()
        if store and perf.events > 0 then store.Perf(deps.Version(), perf.events, perf.total, perf.max) end
    end
    if t0 then
        local spent = started() - t0
        perf.events = perf.events + 1; perf.total = perf.total + spent
        if spent > perf.max then perf.max = spent end
    end
end

-- Notificações dos módulos (chamadas fora do caminho crítico; cada uma é uma comparação e uma gravação).
function API.Fault(entry)
    if type(entry) ~= "table" or entry.category ~= "interface"
        or entry.code=="self_test_runs_trimmed" or entry.code=="organizer_scope_merged"
        or entry.code=="organizer_category_cursor_returned" then return end
    faults = faults + 1
    lastFault = type(entry.code) == "string" and entry.code:sub(1, 48) or "?"
    -- 0.22.0: um erro de interface (brasão, janela, fonte) fica no diagnóstico e nos casos que medem erros de
    -- Lua; não reprova secret_capture, que olha só a captura em instância (diário e valores secretos).
end
function API.Appended(kind)
    if not enabled() or type(kind) ~= "string" then return end
    if kind == "MERCHANT_BUYBACK" then
        record("buyback", true, "vendedor", { "MERCHANT_BUYBACK gravado no diário" })
    end
    local where = instance()
    if where then record("secret_capture", true, "instancia", { kind .. " gravado em instância (" .. where .. ")", "sem erro de Lua" }) end
end
function API.Rejected(kind, code)
    if not enabled() then return end
    code = type(code) == "string" and code:sub(1, 48) or "?"
    if kind == "MERCHANT_BUYBACK" then
        record("buyback", false, "vendedor", { "recompra não gravada no diário", "código " .. code })
    end
    local where = instance()
    if where and SECRET[code] then
        record("secret_capture", true, "instancia", { "recusado por valor secreto (" .. code .. ") em " .. where, "nenhum dado inventado" })
    elseif where and code == CAPTURE_ERROR then
        record("secret_capture", false, "instancia", { "erro de Lua na captura em instância (" .. where .. ")", "código " .. code })
    end
end
-- Wow.RequestSync recusou por combate; popup: a confirmação já estava aberta.
function API.SyncRefused(popup)
    if not enabled() then return end
    syncRefusals = syncRefusals + 1
    record("sync_combat", true, "sincronizar", { "Sincronizar recusado em combate",
        popup and "com a confirmação aberta" or "pelo comando, botão ou menu de addons" })
end
-- Organizar: "start" antes de SortBags, "combat" quando recusado em combate.
function API.Sorted(stage)
    if not enabled() then return end
    if stage == "combat" then
        if combat then combat.sortRefused = combat.sortRefused + 1 end
        return
    end
    if stage ~= "start" or sortWindow then return end
    local window = { mark = #blocked, faults = faults, updates = 0 }
    sortWindow = window
    addon.Performance.Timer("Sentinel.After4",after,API.SORT_WINDOW, function()
        sortWindow = nil
        if not enabled() then return end
        local errors = blockedSince(window.mark)
        local newFaults = faults - window.faults
        record("sort_bags", #errors == 0 and newFaults == 0, "bolsa", {
            "SortBags chamado fora de combate",
            window.updates > 0 and string.format("%d atualizações de bolsa em %d s", window.updates, API.SORT_WINDOW)
                or "sem atualização de bolsa (já organizadas ou recusado pelo jogo)",
            #errors == 0 and "nenhuma ação bloqueada" or ("bloqueado: " .. table.concat(errors, "; ")),
            newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault)) })
    end)
end
-- Cantos (0.23.0): um botão seguro acionou o micro botão `target` da Blizzard. Janela de API.SETTLE s: ação
-- bloqueada ou proibida do NerdWow, ou erro de Lua de interface, reprova. A janela visível vai como evidência (o
-- jogo pode recusar a abertura por regra própria, sem culpa do addon).
local CORNER_FRAMES = { CharacterMicroButton = "CharacterFrame", ProfessionMicroButton = "ProfessionsBookFrame",
    PlayerSpellsMicroButton = "PlayerSpellsFrame", AchievementMicroButton = "AchievementFrame", QuestLogMicroButton = "WorldMapFrame",
    GuildMicroButton = "CommunitiesFrame", LFDMicroButton = "PVEFrame", CollectionsMicroButton = "CollectionsJournal",
    EJMicroButton = "EncounterJournal", HousingMicroButton = "HousingDashboardFrame", StoreMicroButton = "StoreFrame" }
function API.CornerOpened(target)
    if not enabled() or type(target) ~= "string" or not CORNER_FRAMES[target] then return end
    local id = inCombat() and "corner_combat" or "corner_window"
    local mark, faultMark = #blocked, faults
    addon.Performance.Timer("Sentinel.After5",after,API.SETTLE, function()
        if not enabled() then return end
        local errors = blockedSince(mark)
        local newFaults = faults - faultMark
        local frame = CORNER_FRAMES[target]
        record(id, #errors == 0 and newFaults == 0, "cantos", {
            string.format("%s acionado por botão seguro %s", target, id == "corner_combat" and "em combate" or "fora de combate"),
            call(global(frame), "IsVisible") == true and (frame .. " visível") or (frame .. " não visível (o jogo pode recusar)"),
            #errors == 0 and "nenhuma ação bloqueada" or ("bloqueado: " .. table.concat(errors, "; ")),
            newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault)) })
    end)
end
-- Olho do Localizador (0.23.1): `action` é a função do jogo chamada (LFGTeleport, LeaveLFG, ConfirmOrLeaveParty ou
-- LeaveInstanceBySpell). Ação bloqueada ou proibida do NerdWow, ou erro de Lua, na janela de API.SETTLE s reprova.
local LFG_ACTIONS = { LFGTeleport = true, LeaveLFG = true, ConfirmOrLeaveParty = true, LeaveInstanceBySpell = true }
function API.LfgAction(action)
    if not enabled() or not LFG_ACTIONS[action] then return end
    local mark, faultMark = #blocked, faults
    addon.Performance.Timer("Sentinel.After6",after,API.SETTLE, function()
        if not enabled() then return end
        local errors = blockedSince(mark)
        local newFaults = faults - faultMark
        record("lfg_action", #errors == 0 and newFaults == 0, "cantos", {
            action .. " chamado pelo menu do olho, fora de combate",
            #errors == 0 and "nenhuma ação bloqueada" or ("bloqueado: " .. table.concat(errors, "; ")),
            newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault)) })
    end)
end
-- Notificações (0.24.0): o primeiro aviso real de cada tipo por versão grava o tipo e o resultado da pilha ("show",
-- "merge", "quiet", "wait", "off", "filtered" ou "history"). Nunca o título, o nome ou o texto. Reprova só com erro de
-- Lua de interface do NerdWow ou ação bloqueada na janela de API.SETTLE s.
local NTF_TYPES = { talk = true, whisper = true, quest = true, done = true, explore = true, loot = true, ach = true, invite = true,
    order = true, level = true, rep = true }
local NTF_RESULTS = { show = "cartão mostrado", merge = "somado a um cartão (×N)", quiet = "modo discreto: sino",
    wait = "esperando o fim do combate", off = "notificações desligadas: só o histórico", filtered = "tipo desligado: só o histórico",
    history = "só o histórico (abaixo da qualidade mínima)" }
function API.NotifyShown(kind, result)
    if not enabled() or not NTF_TYPES[kind] or not NTF_RESULTS[result] then return end
    local store = deps and deps.Store()
    if not store then return end
    local id = "ntf_" .. kind
    local previous = store.Cases()[id]
    if previous and previous.last and previous.last.version == deps.Version() then return end
    local mark, faultMark = #blocked, faults
    addon.Performance.Timer("Sentinel.After7",after,API.SETTLE, function()
        if not enabled() then return end
        local errors = blockedSince(mark)
        local newFaults = faults - faultMark
        record(id, #errors == 0 and newFaults == 0, "notificacoes", { "tipo " .. kind, NTF_RESULTS[result],
            #errors == 0 and "nenhuma ação bloqueada" or ("bloqueado: " .. table.concat(errors, "; ")),
            newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault)) })
    end)
end
-- Inventário da conta (0.27.0): a primeira foto real de cada lugar por versão grava o lugar, quantos espaços foram lidos
-- e o custo (ms, debugprofilestop). Nunca nome de personagem, de guilda nem de item. Reprova com ação bloqueada ou erro de
-- Lua de interface do NerdWow na janela de API.SETTLE s.
local INV_PLACES = { bags = "bolsas", bank = "banco do personagem", warband = "banco do Bando de Guerra", guild = "banco da guilda" }
function API.InventoryPhoto(place, slots, ms)
    if not enabled() or not INV_PLACES[place] then return end
    local store = deps and deps.Store()
    if not store then return end
    local id = "inv_" .. place
    local previous = store.Cases()[id]
    if previous and previous.last and previous.last.version == deps.Version() then return end
    local mark, faultMark = #blocked, faults
    local fought = inCombat()
    addon.Performance.Timer("Sentinel.After8",after,API.SETTLE, function()
        if not enabled() then return end
        local errors = blockedSince(mark)
        local newFaults = faults - faultMark
        record(id, #errors == 0 and newFaults == 0, "inventario", {
            string.format("%s: %d espaços lidos em %.2f ms%s", INV_PLACES[place], type(slots) == "number" and slots or 0,
                type(ms) == "number" and ms or 0, fought and " (em combate)" or ""),
            #errors == 0 and "nenhuma ação bloqueada" or ("bloqueado: " .. table.concat(errors, "; ")),
            newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault)) })
    end)
end
-- 0.28.0: banco da guilda aberto sem nenhuma aba gravada. Grava só o código do motivo (no_guild, combat, read_only,
-- no_tabs, no_viewable, no_slots); reprova sempre, para aparecer no relatório. Uma vez por motivo e versão.
local GUILD_EMPTY = { no_guild = "guilda do personagem ainda não informada", combat = "aberto em combate",
    read_only = "base só para leitura", no_tabs = "nenhuma aba informada pelo jogo", no_viewable = "nenhuma aba visível para o posto",
    no_slots = "abas visíveis sem nenhum item" }
function API.InventoryGuildEmpty(reason)
    if not enabled() or not GUILD_EMPTY[reason] then return end
    local store = deps and deps.Store()
    if not store then return end
    local previous = store.Cases().inv_guild_empty
    if previous and previous.last and previous.last.version == deps.Version() and type(previous.last.evidence) == "table"
        and tostring(previous.last.evidence[1]):find(reason, 1, true) then return end
    record("inv_guild_empty", false, "inventario", { "motivo " .. reason .. ": " .. GUILD_EMPTY[reason] })
end
-- 0.32.0: janela do banco da guilda depois de uma leitura do NerdWow. summary = { source ("open": leitura passiva na
-- abertura; "sweep": depois da leitura guiada, com a aba do jogador de volta), read (itens lidos pelo NerdWow na aba que a
-- janela mostra), shown (itens que a janela desenha nela, pela mesma chamada de GuildBankFrameMixin:Update), queries
-- (consultas do NerdWow desde a abertura), suspect (respostas vazias que não apagaram a foto), redraws (0.58.0: redesenhos
-- da janela pedidos quando o jogo tinha itens e a janela nenhum ícone) }. read e shown são do mesmo instante (0.58.0). Reprova se o NerdWow leu
-- itens e a janela não mostra nenhum. A primeira por versão e fonte; depois, só as que falham. Só números.
local GUILD_SOURCES = { open = "abertura (leitura passiva)", sweep = "depois da leitura guiada (aba devolvida)" }
function API.GuildRead(trace,read,total,passed)
    if not enabled() and not (addon.BankProof and addon.BankProof.Active()) then return end
    local lines={string.format("abas lidas: %d de %d",read,total),
        "aba/tentativa/ms/resposta/ms desde abertura/ms desde consulta/consultas da sessão/espaços com outra aba ativa/abas com outra ativa"}
    local row={}
    for i,q in ipairs(trace) do
        row[#row+1]=string.format("%d/%d/%d/%d/%d/%d/%d/%d/%d",
            q.tab,q.attempt,q.ms,q.answered,q.openedMs,q.previousMs,q.queries,q.otherSlots,q.otherTabs)
        if i%3==0 or i==#trace then lines[#lines+1]=table.concat(row," "); row={} end
    end
    record("guild_read",passed,"inventario",lines)
end
function API.BankProof(kind,passed,evidence)
    local id=({banco="bank_proof_bank",bando="bank_proof_warband",guilda="bank_proof_guild"})[kind]
    if id then record(id,passed,"autoteste_bancos",evidence) end
end
function API.GuildWindow(summary)
    if not enabled() or type(summary) ~= "table" or not GUILD_SOURCES[summary.source] then return end
    local store = deps and deps.Store()
    if not store then return end
    local function n(value) return type(value) == "number" and value or 0 end
    local passed = n(summary.read) > 0 and n(summary.shown) > 0
    local previous = store.Cases().guild_window
    if previous and previous.last and previous.last.version == deps.Version() and passed and type(previous.last.evidence) == "table"
        and tostring(previous.last.evidence[1]):find(GUILD_SOURCES[summary.source], 1, true) then return end
    record("guild_window", passed, "inventario", {
        string.format("%s: %d itens lidos pelo NerdWow na aba mostrada, %d desenhados pela janela", GUILD_SOURCES[summary.source],
            n(summary.read), n(summary.shown)),
        string.format("consultas do NerdWow desde a abertura: %d; respostas vazias que não apagaram a foto: %d; redesenhos pedidos: %d",
            n(summary.queries), n(summary.suspect), n(summary.redraws)) })
end
-- 0.33.0: tabela de coleta aprendida no saque depois de uma magia de coleta reconhecida pelo nome. Grava o ID e o nome da
-- magia do jogo (nunca item nem jogador) e quantos itens entraram; a primeira por versão.
function API.GatherLearned(spellID, spellName, count)
    if not enabled() or type(spellID) ~= "number" then return end
    local store = deps and deps.Store()
    if not store then return end
    local previous = store.Cases().org_gather
    if previous and previous.last and previous.last.version == deps.Version() then return end
    record("org_gather", true, "inventario", {
        string.format("magia de coleta reconhecida: %d (%s)", spellID, type(spellName) == "string" and spellName:sub(1, 40) or "?"),
        string.format("%d itens novos na tabela de coleta", type(count) == "number" and count or 0) })
end
-- 0.28.0: execução real da organização por tipo de banco (bank, warband, guild). summary = { moves,
-- failed, blocked, ms, stopped, codes }. Reprova com falha, bloqueio, ação bloqueada ou erro de Lua do NerdWow na janela.
-- 0.29.0: codes = { [código] = vezes } das falhas da guilda (só códigos da lista; nunca nome de item, aba ou jogador).
local ORG_CODES = { stale = true, pickup = true, place = true, timeout = true, deposit = true, withdraw = true, locked = true,
    no_source = true, no_space = true, switch = true, no_answer = true }
local ORG_PLACES = { bank = "banco do personagem", warband = "banco do Bando de Guerra", guild = "banco da guilda" }
-- Contagens e motivo da execução. Os nomes do banco e dos itens ficam fora do relatório.
function API.CarryRun(stage,picked,stored,left,free,ms,reason,done,merges,frameStage)
    if not enabled() then return end
    record("org_carry",done==true and ms<=8,"inventario",{
        "etapa: "..(stage==3 and "3 — Guardar na guilda" or "1 — Pegar no banco"),
        string.format("pilhas pegas: %d; guardadas: %d; ficaram: %d",picked,stored,left),
        string.format("espaços livres nas bolsas: %d; quadro mais caro: %.1f ms",free,ms),
        "motivo: "..reason,
        string.format("junções confirmadas: %d",merges or 0),
        type(frameStage)=="string" and ("etapa do quadro mais caro: "..frameStage) or nil,
    })
end
function API.OrganizeRun(place, summary)
    if not enabled() or not ORG_PLACES[place] or type(summary) ~= "table" then return end
    local store = deps and deps.Store()
    if not store then return end
    local id = "org_" .. place
    local mark, faultMark = #blocked, faults
    local function n(value) return type(value) == "number" and value or 0 end
    addon.Performance.Timer("Sentinel.After9",after,API.SETTLE, function()
        if not enabled() then return end
        local errors = blockedSince(mark)
        local newFaults = faults - faultMark
        -- 0.30.0: parar antes do fim (no_source, slow…) reprova; só "cancel" (o jogador) não. A 0.29.0 aprovava "parou: no_source".
        local stoppedEarly = type(summary.stopped) == "string" and summary.stopped ~= "cancel"
        record(id, #errors == 0 and newFaults == 0 and n(summary.failed) == 0 and n(summary.blocked) == 0 and not stoppedEarly, "inventario", {
            string.format("%s: %d movimentos feitos, %d falhas, %d bloqueios em %.0f ms%s", ORG_PLACES[place], n(summary.moves),
                n(summary.failed), n(summary.blocked), n(summary.ms), type(summary.stopped) == "string" and (" (parou: " .. summary.stopped .. ")") or ""),
            -- 0.30.0: ritmo: planos refeitos, respiro médio entre itens e o quadro mais caro do NerdWow na execução.
            string.format("plano refeito %d vezes; respiro médio %.2f s; quadro mais caro %.1f ms; fatia mais cara do preparo %.1f ms", n(summary.replans), n(summary.interval),
                n(summary.maxFrame), n(summary.planSlice))
                -- 0.33.0: a etapa que causou o quadro mais caro (nome da etapa do NerdWow; nunca item ou jogador).
                ..(type(summary.stage) == "string" and ("; etapa do quadro mais caro: " .. summary.stage:sub(1, 40)) or ""),
            (function()
                local list = {}
                for code, times in pairs(type(summary.codes) == "table" and summary.codes or {}) do
                    if ORG_CODES[code] and type(times) == "number" then list[#list + 1] = code .. "×" .. times end
                end
                table.sort(list)
                return #list > 0 and ("falhas: " .. table.concat(list, ", ")) or "nenhuma falha com código"
            end)(),
            #errors == 0 and "nenhuma ação bloqueada" or ("bloqueado: " .. table.concat(errors, "; ")),
            newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault)),
            -- 0.31.0: categorias exclusivas (só contas, sem nomes de itens nem de jogadores).
            string.format("pilhas que ficam por já estar numa aba que aceita: %d; para as sobras: %d; esperam a guilda: %d", n(summary.kept),
                n(summary.leftovers), n(summary.guild))..string.format("; junções confirmadas: %d",n(summary.merges)) })
    end)
end
-- 0.29.0: primeira aplicação real do nome e ícone do grupo às abas da Blizzard (prova de ausência de taint). Aprova sem ação
-- bloqueada nem erro de Lua do NerdWow na janela de API.SETTLE s; reprova (e a opção já foi bloqueada pela organização)
-- com bloqueio. Grava só o banco e quantas abas, nunca nomes.
local TABLOOK = { bank = "banco do personagem e Bando de Guerra", guild = "banco da guilda" }
function API.TabLookApplied(kind, count)
    if not enabled() then return end
    local store = deps and deps.Store()
    if not store then return end
    local place = kind == "guild" and "guild" or "bank"
    local mark, faultMark = #blocked, faults
    addon.Performance.Timer("Sentinel.After10",after,API.SETTLE, function()
        if not enabled() then return end
        local errors = blockedSince(mark)
        local newFaults = faults - faultMark
        record("org_tablook", #errors == 0 and newFaults == 0, "inventario", {
            string.format("%s: nome e ícone aplicados em %d abas", TABLOOK[place], type(count) == "number" and count or 0),
            #errors == 0 and "nenhuma ação bloqueada" or ("bloqueado: " .. table.concat(errors, "; ")),
            newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault)) })
    end)
end
-- Caso gravado (para o autoteste ler a prova da aplicação real).
function API.Case(id)
    local store = deps and deps.Store and deps.Store()
    local case = store and store.Cases and store.Cases()[id]
    return case and case.last or nil
end
-- Ação de um cartão: quest, map, achievement, orders (botão seguro do micro botão), accept, decline (botões do prompt
-- de convite da Blizzard), reply (C_ChatInfo.SendChatMessage) ou chat (ChatFrameUtil.SendTell).
local NTF_ACTIONS = { quest = true, map = true, achievement = true, orders = true, accept = true, decline = true, reply = true, chat = true }
function API.NotifyAction(kind)
    if not enabled() or not NTF_ACTIONS[kind] then return end
    local mark, faultMark = #blocked, faults
    local fought = inCombat()
    addon.Performance.Timer("Sentinel.After11",after,API.SETTLE, function()
        if not enabled() then return end
        local errors = blockedSince(mark)
        local newFaults = faults - faultMark
        record("ntf_action", #errors == 0 and newFaults == 0, "notificacoes", {
            "ação " .. kind .. (fought and " em combate" or " fora de combate"),
            #errors == 0 and "nenhuma ação bloqueada nem proibida" or ("bloqueado: " .. table.concat(errors, "; ")),
            newFaults == 0 and "nenhum erro de Lua do NerdWow" or string.format("%d erros (%s)", newFaults, tostring(lastFault)) })
    end)
end
local function comparable(value)
    if type(value) ~= "string" then return nil end
    value = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
    return value ~= "" and value or nil
end
-- Missão preparada para o pergaminho: cartaz (NPC de origem "object") e objetivo repetido.
function API.QuestShown(model, view, code)
    if not enabled() or type(model) ~= "table" then return end
    local npc = type(model.npc) == "table" and model.npc or {}
    if npc.source == "object" and code ~= "quest_native_quiet" then
        local name = type(npc.name) == "string" and npc.name:match("%S") and #npc.name or 0
        record("quest_board", view ~= nil and name > 0, "missao", {
            view and "pergaminho montado para missão de cartaz" or ("pergaminho recusado (" .. tostring(code) .. ")"),
            name > 0 and string.format("nome do cartaz presente (%d bytes; o texto não é gravado)", name) or "cartaz sem nome",
            "momento " .. tostring(model.moment) })
    end
    local quest = type(model.quest) == "table" and model.quest or {}
    local key = model.moment == "OFFER" and comparable(quest.objectiveText)
    if not key or not view or type(view.paper) ~= "table" then return end
    local repeated = false
    for _, objective in ipairs(type(model.objectives) == "table" and model.objectives or {}) do
        if comparable(objective.text) == key then repeated = true end
    end
    if not repeated then return end
    local shown = comparable(view.paper.objectiveText) == key and 1 or 0
    for _, objective in ipairs(view.paper.objectives or {}) do
        if comparable(objective.text) == key then shown = shown + 1 end
    end
    record("quest_repeated", shown == 1, "missao", { "texto do objetivo igual a um objetivo da lista",
        string.format("aparece %d vez(es) no pergaminho", shown) })
end
-- Leitura (testes e leitor): contadores em memória.
function API.State() return { blocked = #blocked, faults = faults, combat = combat ~= nil, perf = { events = perf.events, total = perf.total, max = perf.max } } end
