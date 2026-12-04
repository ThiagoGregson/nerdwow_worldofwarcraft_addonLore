local addonName, addon = ...
-- Autoteste no cliente real (/nerdwow autoteste). Abre cada interface do NerdWow com dados de
-- exemplo, mede as regiões pelo motor do jogo e grava o resultado em NerdWow_SelfTest.
-- Limites (Ambiente-e-Validação.md): só API pública de addons sobre frames do próprio NerdWow;
-- nenhuma ação protegida, nenhuma entrada simulada, nenhum botão seguro criado em combate,
-- nenhuma escrita no diário. Combate, conversa real ou ação do jogador interrompem e registram.
local API = { POLL = .25, SETTLE = .3, TIMEOUT = 8, MAX_RECORDS = 1500 }
addon.SelfTestAPI = API
local HUD = { "MainActionBar", "MainMenuBar", "MinimapCluster", "PlayerFrame", "ObjectiveTrackerFrame",
    "ChatFrame1", "BagsBar", "MicroMenuContainer" }
local BAGS = addon.NativeBags.NAMES
local INTERRUPTS = { PLAYER_REGEN_DISABLED = "combat", PLAYER_LEAVING_WORLD = "world", CINEMATIC_START = "cinematic",
    PLAY_MOVIE = "cinematic", GOSSIP_SHOW = "interaction", QUEST_GREETING = "interaction", QUEST_DETAIL = "interaction",
    QUEST_PROGRESS = "interaction", QUEST_COMPLETE = "interaction", MERCHANT_SHOW = "interaction" }
local run, inStep = nil, false

local function plain(value)
    if type(issecretvalue) == "function" and issecretvalue(value) then return nil end
    return value
end
-- Leitura defensiva de método de frame: erro ou valor secreto viram nil.
local function call(object, method, ...)
    if type(object) ~= "table" then return nil end
    local fn = object[method]
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, object, ...)
    if not ok then return nil end
    return plain(a), plain(b), plain(c), plain(d)
end
local function global(name) return rawget(_G, name) end
local function now()
    local ok, value = pcall(GetServerTime)
    return ok and plain(value) or nil
end

-- Medição -------------------------------------------------------------------------------------
local function rectOf(object, owner)
    local left, bottom, width, height = call(object, "GetRect")
    if type(left) ~= "number" or type(bottom) ~= "number" or type(width) ~= "number" or type(height) ~= "number" then return nil end
    local base = call(UIParent, "GetEffectiveScale") or 1
    local k = (call(owner or object, "GetEffectiveScale") or base) / base
    return { left = left * k, bottom = bottom * k, width = width * k, height = height * k }, k
end
local function scaled(value, k)
    if type(value) == "number" and value == value then return value * k end
end
local function list(object, method)
    local fn = object and object[method]
    if type(fn) ~= "function" then return {} end
    local ok, result = pcall(function() return { fn(object) } end)
    return ok and result or {}
end
local function firstText(frame)
    for _, region in ipairs(list(frame, "GetRegions")) do
        if call(region, "GetObjectType") == "FontString" then
            local value = call(region, "GetText")
            if type(value) == "string" and value ~= "" then return value end
        end
    end
end
local CONTROLS = { Button = "botão", CheckButton = "botão", EditBox = "campo", Slider = "controle", ItemButton = "item" }
-- Registros no formato de LayoutCheck.Evaluate, a partir dos frames do próprio NerdWow.
function API.Collect(root, paper)
    local records, total = {}, 0
    local function add(record)
        total = total + 1
        if #records < API.MAX_RECORDS then records[#records + 1] = record end
    end
    local function walk(frame, clip, alpha, inPaper, inControl)
        if call(frame, "IsVisible") ~= true then return end
        alpha = alpha * (call(frame, "GetAlpha") or 1)
        if alpha <= .01 then return end
        inPaper = inPaper or (paper ~= nil and frame == paper)
        local kind = call(frame, "GetObjectType")
        local own = rectOf(frame)
        if own and (kind == "ScrollFrame" or call(frame, "DoesClipChildren") == true) then
            clip = clip and addon.LayoutCheck.Intersect(clip, own) or (not clip and own) or nil
            if not clip then return end
        end
        if CONTROLS[kind] and own then
            add({ name = addon.LayoutCheck.Label(CONTROLS[kind], firstText(frame)), kind = "control", rect = own, clip = clip, paper = inPaper })
        end
        inControl = inControl or CONTROLS[kind] ~= nil
        for _, region in ipairs(list(frame, "GetRegions")) do
            local regionKind = call(region, "GetObjectType")
            local regionAlpha = alpha * (call(region, "GetAlpha") or 1)
            if call(region, "IsVisible") == true and regionAlpha > .01 then
                if regionKind == "FontString" then
                    local value = call(region, "GetText")
                    local box, k
                    if type(value) == "string" and value ~= "" then box, k = rectOf(region, frame) end
                    if box then
                        -- Medidas do texto no espaço da região, convertidas para unidades do UIParent como a caixa.
                        local natural = scaled(call(region, "GetUnboundedStringWidth"), k)
                        local tall = scaled(call(region, "GetStringHeight"), k)
                        add({ name = addon.LayoutCheck.Label("texto", value), kind = "text", rect = box, clip = clip, paper = inPaper,
                            ink = addon.LayoutCheck.Ink(box, natural, tall, call(region, "GetJustifyH"), call(region, "GetJustifyV")),
                            natural = natural, wrap = call(region, "CanWordWrap"), truncated = call(region, "IsTruncated") })
                    end
                elseif regionKind == "Texture" and not inControl then
                    local box = rectOf(region, frame)
                    if box then add({ name = "textura", kind = "decor", rect = box, clip = clip, paper = inPaper }) end
                end
            end
        end
        for _, child in ipairs(list(frame, "GetChildren")) do walk(child, clip, alpha, inPaper, inControl) end
    end
    walk(root, nil, 1, false, false)
    return records, total
end

-- Estado de HUD e bolsas da Blizzard: só leitura de alpha e visibilidade.
local function snapshot(names)
    local result = {}
    for _, name in ipairs(names) do
        local frame = global(name)
        if type(frame) == "table" then
            result[name] = { shown = call(frame, "IsShown") == true, alpha = call(frame, "GetAlpha") or 1 }
        end
    end
    return result
end

-- Execução -----------------------------------------------------------------------------------
-- Cada resultado leva a variante da bolsa da cena em andamento (run.variant), quando houver.
local function result(input) if run then input.variant = input.variant or run.variant; run.writer.Result(input) end end
local function skip(input) if run then input.variant = input.variant or run.variant; run.writer.Skip(input) end end
local function wait(seconds)
    local token = run.token
    C_Timer.After(seconds, function() API.Resume(token) end)
    coroutine.yield()
end
local function waitFor(predicate, limit)
    local elapsed = 0
    while elapsed < (limit or API.TIMEOUT) do
        if predicate() then return true end
        wait(API.POLL); elapsed = elapsed + API.POLL
    end
    return predicate()
end

-- Proteção contra ação acidental: as telas de exemplo reaproveitam os renderizadores reais, cujos
-- botões chamam compra, reparo e uso de item reais. Um frame comum (não seguro), invisível, cobre a
-- tela acima delas e recebe mouse, rolagem e teclado. A primeira entrada do jogador interrompe o
-- autoteste e é consumida: nada chega aos botões nem aos atalhos do jogo (propagação desligada;
-- com um frame de teclado visível que não propaga, o WorldFrame não dispara atalhos).
-- SetPropagateKeyboardInput é #nocombat desde o 10.1.5: é chamada uma única vez, na criação, que só
-- acontece em Start, fora de combate. Depois disso a camada só é mostrada ou escondida.
local shield
local function stopByPlayer()
    -- Proteção sem execução ativa (falha inesperada) some ao primeiro toque.
    if not run then if shield then pcall(shield.Hide, shield) end return end
    API.Abort("player_input")
end
local function guard(on)
    if not on then
        if shield then pcall(shield.Hide, shield) end
        return true
    end
    if not shield then
        local ok = pcall(function()
            local frame = CreateFrame("Frame", nil, UIParent)
            frame:Hide()
            frame:SetAllPoints(UIParent)
            frame:SetFrameStrata("FULLSCREEN_DIALOG")
            frame:EnableMouse(true)
            frame:EnableMouseWheel(true)
            frame:EnableKeyboard(true)
            frame:SetPropagateKeyboardInput(false)
            frame:SetScript("OnMouseDown", stopByPlayer)
            frame:SetScript("OnMouseWheel", stopByPlayer)
            frame:SetScript("OnKeyDown", stopByPlayer)
            shield = frame
        end)
        if not ok then return false end
    end
    return pcall(shield.Show, shield)
end
API.Guard = function() return shield end

local function cleanup()
    if not run then return end
    run.closing = true
    guard(false)
    if run.controller then pcall(run.controller.Close) end
    local bag = addon.BagWindow.Surface and addon.BagWindow.Surface()
    if bag and bag.shown and run.bagOpened then pcall(bag.root.Hide, bag.root) end
    -- Configurações do usuário voltam ao valor salvo no início, chave por chave.
    local settings = run.deps.Settings
    for key, value in pairs(run.settings) do
        if settings.Read(key) ~= value then settings.Set(key, value) end
    end
    run.closing = false
end

local function finish(reason)
    if not run or run.done then return end
    run.done = true
    local current = run
    cleanup()
    local mismatched = {}
    for key, value in pairs(current.settings) do
        if current.deps.Settings.Read(key) ~= value then mismatched[#mismatched + 1] = key end
    end
    current.writer.Result({ scene = "geral", check = "settings_restored", passed = #mismatched == 0,
        detail = #mismatched > 0 and ("divergentes: " .. table.concat(mismatched, ", ")) or nil })
    current.writer.Result({ scene = "geral", check = "journal_untouched", passed = current.blockedWrites == 0,
        detail = current.blockedWrites > 0 and string.format("%d escritas bloqueadas", current.blockedWrites) or nil })
    local status = current.writer.Finish(reason, now())
    local summary = current.writer.Summary()
    run = nil
    current.deps.Report(status, summary)
end

function API.Abort(reason)
    if not run or run.done then return end
    run.token = {}
    if reason == "combat" and run.deps.Effects then pcall(run.deps.Effects.Suspend) end
    finish(reason)
end

function API.Resume(token)
    if not run or run.token ~= token or run.done then return end
    inStep = true
    local ok, fault = coroutine.resume(run.co)
    inStep = false
    if not run or run.token ~= token then return end
    if not ok then
        addon.DiagnosticAPI.Record("interface", "self_test_failed", addon.DiagnosticAPI.Capture(fault), { stage = "self_test" })
        result({ scene = "geral", check = "internal_error", passed = false, detail = type(fault) == "string" and fault or "erro interno" })
        finish("internal_error")
    elseif coroutine.status(run.co) == "dead" then
        finish(nil)
    end
end

local function platform()
    local real = addon.ConversationPlatform
    -- Nenhum painel da Blizzard é tocado e nenhuma ação de jogo é executada: qualquer escolha,
    -- ação ou fechamento pelo jogador apenas interrompe o autoteste.
    local function interrupted() if run and not run.closing then API.Abort("player_input") end end
    return { Defer = real.Defer, InCombat = real.InCombat, KeyAllowed = real.KeyAllowed,
        CanPresent = function() return not real.InCombat() end,
        TakeNative = function() end, RestoreNative = function() return true end, HasPending = function() return false end,
        Select = interrupted, QuestAction = interrupted, Close = interrupted }
end

local function expectHUD(scene, size, before, hidden)
    local failed = {}
    for name, state in pairs(before) do
        if state.shown and state.alpha > .05 then
            local alpha = call(global(name), "GetAlpha") or 1
            if hidden and alpha > .05 or not hidden and math.abs(alpha - state.alpha) > .02 then failed[#failed + 1] = name end
        end
    end
    return failed
end

local function measure(scene, size, root, paper, expect)
    local records, total = API.Collect(root, paper)
    local screen = rectOf(UIParent) or { left = 0, bottom = 0, width = 0, height = 0 }
    screen.left, screen.bottom = 0, 0
    local failures = addon.LayoutCheck.Evaluate(records, { screen = screen, paper = paper and rectOf(paper) or nil }) or {}
    if total > #records then skip({ scene = scene, textSize = size, check = "layout_limit", detail = string.format("%d de %d regiões", #records, total) }) end
    for _, failure in ipairs(failures) do
        result({ scene = scene, textSize = size, check = failure.check, region = failure.region, detail = failure.detail, passed = false })
    end
    if #failures == 0 then result({ scene = scene, textSize = size, check = "layout", passed = true }) end
    if expect then expect(records) end
end

-- Preferência bagEnabled da cena, trocada temporariamente pelo mesmo caminho das Configurações;
-- o valor original volta em cleanup, chave por chave. A variante vai para cada resultado.
local function useBag(scene)
    run.variant = nil
    if scene.bagEnabled == nil then return end
    local settings = run.deps.Settings
    if settings.Read("bagEnabled") ~= scene.bagEnabled then
        settings.Set("bagEnabled", scene.bagEnabled)
        wait(API.SETTLE)
    end
    run.variant = addon.SelfTest.BAG_VARIANTS[scene.bagEnabled]
end
local function anyNativeBag() return #addon.NativeBags.Rects() > 0 end

local function viewScene(scene)
    local deps, F = run.deps, addon.SelfTestFixtures
    useBag(scene)
    for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        -- Modo bolsas: as bolsas abertas pelo jogador precisam continuar abertas até cada cena de comércio.
        if run.mode == "bolsas" and scene.merchant then
            result({ scene = scene.id, textSize = size, check = "bags_open", passed = anyNativeBag(),
                detail = not anyNativeBag() and "bolsas da Blizzard fechadas antes da cena" or nil })
        end
        local before = { hud = snapshot(HUD), bags = snapshot(BAGS) }
        local model = scene.model()
        local preferences = deps.Settings.Get(); preferences.textSize = size
        local controller = addon.ConversationController.New({ GetModel = function() return run and model or nil end,
            IsEnabled = function() return run ~= nil end, GetPreferences = function() return preferences end,
            Prepare = function(value)
                if value.kind == "merchant" then
                    local view, code = addon.MerchantPresentation.Build(value)
                    if not view then return nil, code end
                    -- Mesma regra da composição (Bootstrap): a variante vem da preferência, não da cena.
                    view.bagPreferences = deps.Settings.Get()
                    view.nativeBags = view.bagPreferences.bagEnabled == false
                    if not view.nativeBags then
                        -- Conteúdo real das bolsas, só leitura: cada espaço corresponde ao item mostrado.
                        local raw = addon.BagAPI.Read()
                        view.bag = raw and addon.Bag.Snapshot(raw) or nil
                    end
                    return view
                end
                if value.quest then return addon.QuestPresentation.Build(value, F.QuestState(value), nil) end
                return addon.Conversation.Build(value)
            end,
            Platform = platform(), View = addon.ConversationView, Effects = deps.Effects, Try = addon.DiagnosticAPI.Try,
            Diagnose = function(fault, context)
                result({ scene = scene.id, textSize = size, check = "interface_error", passed = false,
                    region = context and context.stage, detail = type(fault) == "table" and fault.message or tostring(fault) })
            end,
            Report = function() end })
        run.controller = controller
        controller.Refresh()
        local opened = waitFor(function()
            local surface = addon.ConversationView.Surface()
            if surface and surface.shown then controller.Complete() end
            return surface and surface.settled
        end)
        wait(API.SETTLE)
        local surface = addon.ConversationView.Surface()
        result({ scene = scene.id, textSize = size, check = "opened", passed = opened and surface ~= nil and call(surface.root, "IsVisible") == true,
            detail = not opened and string.format("não estabilizou em %d s", API.TIMEOUT) or nil })
        if opened and surface then
            if scene.paper then
                result({ scene = scene.id, textSize = size, check = "paper_visible", passed = call(surface.paper, "IsVisible") == true })
            end
            measure(scene.id, size, surface.root, scene.paper and surface.paper or nil, function(records)
                if not scene.merchant then return end
                local found = false
                for _, record in ipairs(records) do if record.name == addon.LayoutCheck.Label("texto", addon.Text.bagTitle) then found = true end end
                if not scene.nativeBags and not addon.BagAPI.Read() then
                    skip({ scene = scene.id, textSize = size, check = "bag_column", detail = "leitura das bolsas indisponível" })
                else
                    result({ scene = scene.id, textSize = size, check = "bag_column", passed = found == not scene.nativeBags,
                        detail = scene.nativeBags and "coluna da bolsa visível com a bolsa desligada" or "coluna da bolsa ausente" })
                end
            end)
            local hide = scene.hud and deps.Settings.Read("hideGameUI") == true and deps.Settings.Read("dialogEnabled") == true
            local open = false
            for _, state in pairs(before.bags) do if state.shown then open = true end end
            if scene.nativeBags then
                -- Bolsas da Blizzard abertas pelo jogador antes do autoteste: fora do pergaminho da loja.
                if open then
                    local touching = {}
                    local paperRect = surface.paper and rectOf(surface.paper)
                    for _, bag in ipairs(addon.NativeBags.Rects()) do
                        local hit = paperRect and addon.LayoutCheck.Intersect(bag, paperRect)
                        if hit and hit.width > addon.LayoutCheck.OVERLAP and hit.height > addon.LayoutCheck.OVERLAP then
                            touching[#touching + 1] = string.format("%s (%.1f×%.1f)", bag.name, hit.width, hit.height)
                        end
                    end
                    result({ scene = scene.id, textSize = size, check = "bags_clear", passed = paperRect ~= nil and #touching == 0,
                        detail = paperRect and table.concat(touching, ", ") or "pergaminho sem medida" })
                else
                    skip({ scene = scene.id, textSize = size, check = "bags_clear", detail = "bolsas da Blizzard fechadas no início" })
                end
            end
            if hide then
                local failed = expectHUD(scene.id, size, before.hud, true)
                result({ scene = scene.id, textSize = size, check = "hud_hidden", passed = #failed == 0, detail = table.concat(failed, ", ") })
                if scene.merchant then
                    -- Bolsa do NerdWow ligada: bolsas da Blizzard recolhidas. Desligada: visíveis, no alfa de antes.
                    local check = scene.nativeBags and "bags_visible" or "bags_hidden"
                    if open then
                        failed = expectHUD(scene.id, size, before.bags, not scene.nativeBags)
                        result({ scene = scene.id, textSize = size, check = check, passed = #failed == 0, detail = table.concat(failed, ", ") })
                    else
                        skip({ scene = scene.id, textSize = size, check = check, detail = "bolsas da Blizzard fechadas no início" })
                    end
                end
            elseif scene.hud then
                skip({ scene = scene.id, textSize = size, check = "hud_hidden", detail = "opção Ocultar a interface desligada" })
            end
        end
        run.closing = true; controller.Close(); run.closing = false
        local closed = waitFor(function()
            local value = addon.ConversationView.Surface()
            return not (value and call(value.root, "IsVisible"))
                and #expectHUD(scene.id, size, before.hud, false) == 0 and #expectHUD(scene.id, size, before.bags, false) == 0
        end, 4)
        result({ scene = scene.id, textSize = size, check = "closed_restored", passed = closed,
            detail = not closed and table.concat(expectHUD(scene.id, size, before.hud, false), ", ") or nil })
        run.controller = nil
    end
    run.variant = nil
end

local function bagScene(scene)
    local deps, window = run.deps, addon.BagWindow
    useBag(scene)
    if not window.Surface or not window.Surface() or deps.Settings.Read("bagEnabled") ~= true then
        skip({ scene = scene.id, check = "bag_window", detail = "bolsa do NerdWow desligada ou ainda não criada" })
        return
    end
    for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        deps.Settings.Set("textSize", size)
        wait(API.SETTLE)
        local opened = window.Toggle(-1) and waitFor(function() local s = window.Surface(); return s and s.shown end, 3)
        if not opened then
            skip({ scene = scene.id, textSize = size, check = "bag_window", detail = "a janela recusou abrir (bolsas da Blizzard abertas ou atalho indisponível)" })
            return
        end
        run.bagOpened = true
        wait(API.SETTLE * 3)
        local surface = window.Surface()
        result({ scene = scene.id, textSize = size, check = "opened", passed = surface.shown == true })
        local native = global("IsAnyBagOpen")
        local anyNative = type(native) == "function" and plain(native()) == true
        result({ scene = scene.id, textSize = size, check = "native_bags_closed", passed = not anyNative })
        measure(scene.id, size, surface.root, surface.root)
        window.Toggle(-1)
        local closed = waitFor(function() local s = window.Surface(); return s and not s.shown end, 3)
        run.bagOpened = not closed
        result({ scene = scene.id, textSize = size, check = "closed_restored", passed = closed })
    end
end

local function body()
    local F = addon.SelfTestFixtures
    local scenes = {
        { id = "conversa", hud = true, model = F.Gossip },
        { id = "missao_oferta", hud = true, paper = true, model = function() return F.Quest("OFFER") end },
        { id = "missao_progresso", hud = true, paper = true, model = function() return F.Quest("PROGRESS") end },
        { id = "missao_conclusao", hud = true, paper = true, model = function() return F.Quest("COMPLETE") end },
        -- Comércio nas duas variantes da preferência bagEnabled, independente do valor do jogador.
        { id = "vendedor", hud = true, paper = true, merchant = true, nativeBags = true, bagEnabled = false,
            model = function() return addon.Merchant.Snapshot(F.Merchant()) end },
        { id = "bolsa_vendedor", hud = true, paper = true, merchant = true, nativeBags = false, bagEnabled = true,
            model = function() return addon.Merchant.Snapshot(F.Merchant()) end },
        { id = "bolsa", bag = true, bagEnabled = true },
    }
    for _, scene in ipairs(scenes) do
        -- Modo bolsas: só as cenas de comércio, primeiro, para que nada feche as bolsas antes delas.
        if run.mode ~= "bolsas" or scene.merchant then
            if scene.bag then bagScene(scene) else viewScene(scene) end
            run.variant = nil
        end
    end
end

-- Contrato com a composição -------------------------------------------------------------------
-- deps = { Settings, Store, Effects, Busy(), Report(status, summary) }
function API.Start(deps)
    if run then return nil, "self_test_running" end
    if addon.ConversationPlatform.InCombat() then return nil, "self_test_combat" end
    if deps.Busy() then return nil, "self_test_busy" end
    -- Modo bolsas: as bolsas da Blizzard precisam estar abertas pelo jogador. O addon não as abre:
    -- OpenAllBags vindo de addon contamina os botões de item (Ambiente-e-Validação.md, 0.15.4).
    local mode = deps.Mode == "bolsas" and "bolsas" or nil
    if mode and not anyNativeBag() then return nil, "self_test_bags_closed" end
    -- CVar taintLog só é lida (nunca alterada): diz se esta execução pode deixar evidência de taint.
    local taintLog
    local cvars = global("C_CVar")
    if type(cvars) == "table" and type(cvars.GetCVar) == "function" then
        local ok, value = pcall(cvars.GetCVar, "taintLog")
        taintLog = ok and tonumber(plain(value)) or nil
    end
    local clientVersion, clientBuild, _, clientInterface = GetBuildInfo()
    local tocInterface = C_AddOns and C_AddOns.GetAddOnMetadata and tonumber(C_AddOns.GetAddOnMetadata(addonName, "Interface"))
    if not tocInterface and C_AddOns and type(C_AddOns.GetAddOnInterfaceVersion) == "function" then
        local ok, value = pcall(C_AddOns.GetAddOnInterfaceVersion, addonName)
        tocInterface = ok and tonumber(plain(value)) or nil
    end
    local width, height = GetPhysicalScreenSize()
    -- Proteção antes de gravar a execução: sem ela, nada é aberto e nada é registrado.
    if not guard(true) then guard(false); return nil, "self_test_guard" end
    -- Daqui em diante a camada está visível: qualquer erro antes de a execução existir a desfaz.
    local started, fault = pcall(function()
        local writer = deps.Store.Begin({ version = addon.Wow.Version(), clientVersion = plain(clientVersion), clientBuild = plain(clientBuild),
            clientInterface = tonumber(plain(clientInterface)), tocInterface = tocInterface,
            screenWidth = plain(width), screenHeight = plain(height), uiWidth = call(UIParent, "GetWidth"),
            uiHeight = call(UIParent, "GetHeight"), uiScale = call(UIParent, "GetEffectiveScale"), startedAt = now(),
            mode = mode, taintLog = taintLog })
        local build = addon.SelfTest.CompareBuild(plain(clientVersion), tonumber(plain(clientInterface)), tocInterface)
        if build.passed == nil then writer.Skip({ scene = "geral", check = "interface_version", detail = build.detail })
        else writer.Result({ scene = "geral", check = "interface_version", passed = build.passed, detail = build.detail }) end
        run = { deps = deps, writer = writer, token = {}, settings = deps.Settings.Get(), blockedWrites = 0, mode = mode }
        run.co = coroutine.create(body)
    end)
    if not started then
        if run then finish("internal_error") else guard(false) end
        addon.DiagnosticAPI.Record("interface", "self_test_failed", addon.DiagnosticAPI.Capture(fault), { stage = "self_test" })
        return nil, "internal_error"
    end
    API.Resume(run.token)
    return true
end
function API.Running() return run ~= nil end
-- Verdadeiro só enquanto o código do autoteste executa: a composição recusa escrever no diário.
function API.InStep() return inStep end
function API.BlockedWrite() if run then run.blockedWrites = run.blockedWrites + 1 end end
function API.Handle(event)
    local reason = INTERRUPTS[event]
    if run and reason then API.Abort(reason) end
end
