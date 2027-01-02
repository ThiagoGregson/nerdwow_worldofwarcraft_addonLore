local addonName, addon = ...
-- Autoteste no cliente real (/nerdwow autoteste). Abre cada interface do NerdWow com dados de
-- exemplo, mede as regiões pelo motor do jogo e grava o resultado em NerdWow_SelfTest.
-- A abertura nativa deliberada só ocorre nesta execução e exige recarga ao final.
-- Nenhuma entrada é simulada, nenhum botão seguro é criado em combate,
-- nenhuma escrita no diário. Combate, conversa real ou ação do jogador interrompem e registram.
local API = { POLL = .25, SETTLE = .3, TIMEOUT = 8, ART_WAIT = 6, PRIVACY_SETTLE = .15, MAX_RECORDS = 1500 }
addon.SelfTestAPI = API
local HUD = { "NerdWowActionBars", "NerdWowPlayerFrame", "MainActionBar", "MainMenuBar", "MinimapCluster", "PlayerFrame", "ObjectiveTrackerFrame",
    "ChatFrame1", "BagsBar", "MicroMenuContainer" }
local BAGS = addon.NativeBags.NAMES
local INTERRUPTS = { PLAYER_REGEN_DISABLED = "combat", PLAYER_LEAVING_WORLD = "world", CINEMATIC_START = "cinematic",
    PLAY_MOVIE = "cinematic", GOSSIP_SHOW = "interaction", QUEST_GREETING = "interaction", QUEST_DETAIL = "interaction",
    QUEST_PROGRESS = "interaction", QUEST_COMPLETE = "interaction", MERCHANT_SHOW = "interaction" }
local run, inStep = nil, false
local contaminatedWriter, reloadPending, reloadWindow, reminderQueued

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

-- Igualdade profunda de valores simples e tabelas (configurações e camadas de peças).
local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do if not same(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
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
-- Registros no formato de LayoutCheck.Evaluate, a partir dos frames do próprio NerdWow. windowParts (0.23.1, opcional):
-- { [frame] = nome da parte } da moldura da Identidade (LayoutCheck.WindowParts); cada texto leva a parte que o contém.
local EMPTY = { left = 0, bottom = 0, width = 0, height = 0 }
function API.Collect(root, paper, windowParts)
    local records, total, forbidden = {}, 0, false
    local function add(record)
        total = total + 1
        if #records < API.MAX_RECORDS then records[#records + 1] = record end
    end
    local function walk(frame, clip, alpha, inPaper, inControl, part, scrolled)
        if call(frame, "IsVisible") ~= true then return end
        alpha = alpha * (call(frame, "GetAlpha") or 1)
        if alpha <= .01 then return end
        inPaper = inPaper or (paper ~= nil and frame == paper)
        local kind = call(frame, "GetObjectType")
        if kind=="EditBox" then
            local value=call(frame,"GetText")
            if type(value)=="string" and value:find("(mockup)",1,true) then forbidden=true end
        end
        local own = rectOf(frame)
        if not part and windowParts and windowParts[frame] then part = windowParts[frame] end
        if part and kind == "ScrollFrame" then scrolled = true end
        if own and (kind == "ScrollFrame" or call(frame, "DoesClipChildren") == true) then
            clip = clip and addon.LayoutCheck.Intersect(clip, own) or (not clip and own) or nil
            -- Todo recortado: numa rolagem não aparece; na parte da janela é texto escondido pela borda (window_overflow).
            if not clip then
                if scrolled or not part then return end
                clip = EMPTY
            end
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
                    if type(value)=="string" and value:find("(mockup)",1,true) then forbidden=true end
                    local box, k
                    if type(value) == "string" and value ~= "" then box, k = rectOf(region, frame) end
                    if box then
                        -- Medidas do texto no espaço da região, convertidas para unidades do UIParent como a caixa.
                        local natural = scaled(call(region, "GetUnboundedStringWidth"), k)
                        local tall = scaled(call(region, "GetStringHeight"), k)
                        add({ name = addon.LayoutCheck.Label("texto", value), kind = "text", rect = box, clip = clip, paper = inPaper,
                            ink = addon.LayoutCheck.Ink(box, natural, tall, call(region, "GetJustifyH"), call(region, "GetJustifyV")),
                            natural = natural, wrap = call(region, "CanWordWrap"), truncated = call(region, "IsTruncated"),
                            part = part, scrolled = scrolled })
                    end
                elseif regionKind == "Texture" and not inControl then
                    local box = rectOf(region, frame)
                    if box then add({ name = "textura", kind = "decor", rect = box, clip = clip, paper = inPaper }) end
                end
            end
        end
        for _, child in ipairs(list(frame, "GetChildren")) do walk(child, clip, alpha, inPaper, inControl, part, scrolled) end
    end
    walk(root, nil, 1, false, false, nil, false)
    return records, total, forbidden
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

-- Alcance do clique na cena em produção, sem incluir a proteção exclusiva do autoteste.
local STRATA = { WORLD = 1, BACKGROUND = 2, LOW = 3, MEDIUM = 4, HIGH = 5, DIALOG = 6,
    FULLSCREEN = 7, FULLSCREEN_DIALOG = 8, TOOLTIP = 9 }
local function hasArea(rect)
    return rect and rect.width > 0 and rect.height > 0
end
local function reactsToClick(frame)
    local enabled = call(frame, "IsMouseClickEnabled")
    if enabled == nil then enabled = call(frame, "IsMouseEnabled") end
    return enabled == true
end
-- Botão de item: os das bolsas da Blizzard (pool "ItemButton" com ContainerFrameItemButtonTemplate,
-- filhos diretos de cada ContainerFrame no 12.1.5) e os da BagView (mesmo template, dentro do pergaminho).
-- ItemButton é declarado em XML sobre Button: GetObjectType pode responder "Button". O mixin do template
-- expõe GetSlotAndBagID, que identifica o botão sem depender do nome do tipo. GetBagID sozinho não basta:
-- o PortraitButton (ícone da bolsa) também o tem e não é item; ele entra como controle da bolsa.
local function isItemButton(frame)
    local kind = call(frame, "GetObjectType")
    if kind == "ItemButton" or call(frame, "IsObjectType", "ItemButton") == true then return true end
    return (kind == "Button" or kind == "CheckButton") and type(frame.GetSlotAndBagID) == "function"
end
-- Percorre os frames visíveis a partir das raízes. Recorte vem só de ScrollFrame ou DoesClipChildren:
-- o retângulo medido é a parte que fica dentro da área visível.
-- itemSet (0.59.3): frames que contam como botão de item além dos do jogo (casas desenhadas da aba Bolsas fictícia).
local function mouseFrames(roots, itemsOnly, itemSet)
    local result, seen = {}, {}
    local function visit(frame, clip)
        if type(frame) ~= "table" or seen[frame] or call(frame, "IsVisible") ~= true then return end
        seen[frame] = true
        local own = rectOf(frame)
        local rect = own
        if clip and rect then rect = addon.LayoutCheck.Intersect(rect, clip) end
        if itemsOnly and (isItemButton(frame) or itemSet and itemSet[frame]) or not itemsOnly and reactsToClick(frame) then
            result[#result + 1] = { frame = frame, rect = rect, own = own, clickable = reactsToClick(frame),
                alpha = call(frame, "GetEffectiveAlpha") or 1,
                strata = STRATA[call(frame, "GetFrameStrata")], level = call(frame, "GetFrameLevel"),
                clipped = clip ~= nil and hasArea(own) and not hasArea(rect) }
        end
        if call(frame, "DoesClipChildren") == true or call(frame, "GetObjectType") == "ScrollFrame" then
            if not hasArea(rect) then return end
            clip = rect
        end
        for _, child in ipairs(list(frame, "GetChildren")) do visit(child, clip) end
    end
    for _, root in ipairs(roots) do visit(root) end
    return result
end
local function ancestorOf(parent, child)
    while child do
        if parent == child then return true end
        child = call(child, "GetParent")
    end
    return false
end
local function overlaps(a, b)
    local hit = a and b and addon.LayoutCheck.Intersect(a, b)
    return hit and hit.width > .5 and hit.height > .5
end
-- Sem botão medível, o detalhe diz o que foi visto e por que cada candidato saiu da conta.
-- `wider` (opcional) é varrido só nesse caso, para contar botões de item fora das raízes informadas.
local function discarded(items, roots, wider, itemSet)
    local counts = { clipped = 0, mouse = 0, area = 0, alpha = 0, outside = 0 }
    for _, item in ipairs(items) do
        if item.clipped then counts.clipped = counts.clipped + 1
        elseif not hasArea(item.own) then counts.area = counts.area + 1
        elseif item.alpha <= .01 then counts.alpha = counts.alpha + 1
        elseif not item.clickable then counts.mouse = counts.mouse + 1 end
    end
    for _, item in ipairs(wider and mouseFrames(wider, true, itemSet) or {}) do
        local inside = false
        for _, root in ipairs(roots) do if ancestorOf(root, item.frame) then inside = true end end
        if not inside then counts.outside = counts.outside + 1 end
    end
    return string.format("nenhum botão de item visível; vistos %d; descartados: recorte %d, sem mouse %d, sem área %d, transparentes %d, fora da raiz %d",
        #items, counts.clipped, counts.mouse, counts.area, counts.alpha, counts.outside)
end
-- Identificação de um frame no detalhe da falha: rótulo da raiz bloqueadora que o contém (`names`,
-- frame → rótulo), tipo, nome, camada, nível e retângulo em unidades do UIParent.
local STRATA_NAMES = {}
for name, order in pairs(STRATA) do STRATA_NAMES[order] = name end
local function owner(frame, names)
    local node = frame
    while node and names do
        if names[node] then return names[node] end
        node = call(node, "GetParent")
    end
end
local function describe(entry, names, fallback)
    local frame = entry.frame
    local rect = entry.rect or entry.own
    local where = rect and string.format("%.0f,%.0f %.0f×%.0f", rect.left, rect.bottom, rect.width, rect.height) or "sem medida"
    local name = call(frame, "GetName") or call(call(frame, "GetParent"), "GetName")
    return string.format("%s (%s%s, %s %s, %s)", owner(frame, names) or fallback, call(frame, "GetObjectType") or "?",
        name and " " .. name or "", entry.strata and STRATA_NAMES[entry.strata] or "camada ?", tostring(entry.level or "?"), where)
end
-- `names` (opcional): rótulos das raízes bloqueadoras, para o detalhe dizer qual peça cobre o botão.
-- controls: frames da bolsa que não são item (PortraitButton), conferidos do mesmo jeito.
function API.CheckClicks(roots, blockers, wider, names, controls, itemSet)
    local items, mouse = mouseFrames(roots, true, itemSet), mouseFrames(blockers, false)
    local extra = mouseFrames(controls or {}, false)
    for _, control in ipairs(extra) do
        local own = false
        for _, other in ipairs(controls or {}) do if other == control.frame then own = true end end
        if own then control.control = true; items[#items + 1] = control end
    end
    local visible = 0
    for _, item in ipairs(items) do
        if not item.clipped and hasArea(item.own) and item.alpha > .01 and item.clickable then
            if not item.control then visible = visible + 1 end
            if not hasArea(item.rect) or not item.strata or not item.level then
                return false, "botão de item sem geometria ou camada"
            end
            for _, other in ipairs(mouse) do
                if other.frame ~= item.frame and not ancestorOf(other.frame, item.frame)
                    and not ancestorOf(item.frame, other.frame)
                    and (not other.strata or other.strata > item.strata or other.strata == item.strata
                        and (not other.level or other.level >= item.level))
                    and (not other.rect and not other.clipped or overlaps(item.rect, other.rect)) then
                    return false, describe(other, names, "frame NerdWow") .. (item.control and " sobre controle " or " sobre botão de item ")
                        .. describe(item, nil, "da bolsa")
                end
            end
        end
    end
    if visible == 0 then return false, discarded(items, roots, wider, itemSet) end
    return true
end

-- Divide a tela nas bordas dos retângulos. Em cada célula significativa, exatamente um
-- conjunto deve cobri-la: partes do escudo ou união das bolsas. Tolerância de .5 unidade UI.
function API.CheckShield(screen, bags, parts)
    if not hasArea(screen) then return false end
    local x, y, shieldRects = {}, {}, {}
    local function edges(rect)
        x[#x + 1], x[#x + 2] = rect.left, rect.left + rect.width
        y[#y + 1], y[#y + 2] = rect.bottom, rect.bottom + rect.height
    end
    edges(screen)
    local function inside(rect, px, py)
        return rect.left <= px and px < rect.left + rect.width and rect.bottom <= py and py < rect.bottom + rect.height
    end
    local function covered(rects, px, py)
        for _, rect in ipairs(rects) do if inside(rect, px, py) then return true end end
        return false
    end
    for _, rect in ipairs(bags) do edges(rect) end
    for _, part in ipairs(parts) do
        if call(part, "IsVisible") == true then
            if not reactsToClick(part) then return false end
            local rect = rectOf(part)
            if not rect then return false end
            if hasArea(rect) then shieldRects[#shieldRects + 1] = rect; edges(rect) end
        end
    end
    table.sort(x); table.sort(y)
    for i = 2, #x do
        for j = 2, #y do
            if x[i] - x[i - 1] > .5 and y[j] - y[j - 1] > .5 then
                local px, py = (x[i] + x[i - 1]) / 2, (y[j] + y[j - 1]) / 2
                if inside(screen, px, py) and covered(bags, px, py) == covered(shieldRects, px, py) then return false end
            end
        end
    end
    return #shieldRects > 0
end

-- Execução -----------------------------------------------------------------------------------
-- Cada resultado leva a variante da bolsa (run.variant) e o tema (run.theme) da abertura em andamento.
local function result(input)
    if run then input.variant = input.variant or run.variant; input.theme = input.theme or run.theme; run.writer.Result(input) end
end
-- Tema da abertura com print: o Nerdistórias, único aprovado (SelfTest.THEME_APPROVED). key: tema de uma
-- medida só de geometria (SelfTest.THEMES_PENDING).
local function useTheme(key)
    run.theme = key or addon.SelfTest.THEME_APPROVED
    run.writer.Theme(run.theme)
    return run.theme
end
local function checkTheme(scene, size, applied)
    result({ scene = scene, textSize = size, check = "theme", passed = applied == run.theme,
        detail = applied ~= run.theme and ("aplicado " .. tostring(applied)) or nil })
end
local function wait(seconds)
    local token = run.token
    addon.Performance.Timer("SelfTest.After",C_Timer.After,seconds, function() API.Resume(token) end)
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
-- 0.57.0: como pcall, mas aceita wait() dentro. O Lua 5.1 do cliente não cede através de pcall ("attempt to yield across
-- C-call boundary"; o LuaJIT dos testes offline cede): fn roda numa corrotina própria, cada pausa é repassada à de fora
-- (como em runScene) e um erro volta como (false, erro) para quem chamou registrar.
local function protect(fn, ...)
    local co = coroutine.create(fn)
    local ok, value = coroutine.resume(co, ...)
    while ok and coroutine.status(co) ~= "dead" do
        coroutine.yield()
        ok, value = coroutine.resume(co)
    end
    return ok, value
end

-- No Retail houve JPEG fechado 35,655 s após o carimbo do pedido. Não sobrepor pedidos:
-- SCREENSHOT_SUCCEEDED e SCREENSHOT_FAILED não carregam um identificador.
local SHOT_TIMEOUT=45
-- O arquivo fica em Screenshots com a hora local no nome; o relatório guarda essa hora (writer.Shot) e
-- Tools\Read-NerdWowSelfTest.ps1 liga cada cena ao arquivo. Nada é apagado nem renomeado.
-- Os eventos chegam pela composição (Bootstrap → API.Handle).
-- Retângulo da superfície em pixels da tela (origem no canto superior esquerdo), para o leitor recortar o
-- print e compará-lo com o mockup. nil = a tela inteira.
local function pixelRect(frame)
    local width, height = GetPhysicalScreenSize()
    local uiWidth, uiHeight = call(UIParent, "GetWidth"), call(UIParent, "GetHeight")
    width, height = plain(width), plain(height)
    if type(width) ~= "number" or type(height) ~= "number" or type(uiWidth) ~= "number" or type(uiHeight) ~= "number"
        or uiWidth <= 0 or uiHeight <= 0 then return nil end
    local rect = frame and rectOf(frame) or { left = 0, bottom = 0, width = uiWidth, height = uiHeight }
    if not rect then return nil end
    local kx, ky = width / uiWidth, height / uiHeight
    return { left = math.max(0, math.floor(rect.left * kx + .5)), top = math.max(0, math.floor((uiHeight - rect.bottom - rect.height) * ky + .5)),
        width = math.floor(rect.width * kx + .5), height = math.floor(rect.height * ky + .5) }
end
-- 0.56.2: retângulo padrão (pixels físicos, como pixelRect) da janela redimensionável id no texto e na escala atuais:
-- Pieces.Place com a camada sem posição e tamanho das janelas (Window.DefaultLayout). nil para peça não redimensionável.
local function defaultPixelRect(id)
    local spec = id and addon.Pieces.Get(id)
    local profiles, settings = run.deps.Profiles, run.deps.Settings
    if not spec or not spec.resizable or not profiles then return nil end
    local width, height = GetPhysicalScreenSize()
    width, height = plain(width), plain(height)
    local d = addon.DiagnosticAPI.Dimensions(UIParent)
    local uiWidth, uiHeight = d.viewportWidth, d.viewportHeight
    if type(width) ~= "number" or type(height) ~= "number" or type(uiWidth) ~= "number" or type(uiHeight) ~= "number"
        or uiWidth <= 0 or uiHeight <= 0 then return nil end
    local placed = addon.Pieces.Place(id, uiWidth, uiHeight, addon.FontAPI.Scale(settings.Read("textSize")),
        addon.Window.DefaultLayout(profiles.Pieces()), { scale = settings.Read("interfaceScale"), alpha = settings.Read("pieceAlpha") })
    if not placed then return nil end
    local kx, ky = width / uiWidth, height / uiHeight
    return { left = math.max(0, math.floor(placed.left * kx + .5)), top = math.max(0, math.floor(placed.top * ky + .5)),
        width = math.floor(placed.width * kx + .5), height = math.floor(placed.height * ky + .5) }, placed, kx, ky
end
-- Diferença máxima, em pixels físicos, entre o retângulo do print e o padrão: só o arredondamento (0.56.3). A diferença
-- de 2 a 8 px da 0.56.2 vinha da área livre lida antes de o minimapa e o canto direito se reposicionarem com o novo
-- Tamanho do texto. Desde o ADR-020 o lugar padrão não depende do minimapa nem do canto reais.
local DEFAULT_RECT_TOLERANCE = 1
local function rectDistance(a, b)
    if not a or not b then return math.huge end
    return math.max(math.abs(a.left - b.left), math.abs(a.top - b.top), math.abs(a.width - b.width), math.abs(a.height - b.height))
end
local function rectText(r) return r and string.format("%d,%d %d×%d", r.left, r.top, r.width, r.height) or "sem retângulo" end

-- 0.24.2: o print é da tela inteira. No instante dele, ShotPrivacy esconde o chat, os nomes e placas de outros
-- jogadores, os quadros de grupo e de alvo e a pilha de notificações (fora das cenas dela), e devolve tudo logo
-- depois. shot_private reprova (e o print não é tirado) se algo continuar visível; shot_restored reprova se algo
-- não voltar. Uma interrupção no meio devolve tudo em finish; uma queda, no login seguinte (API.PrivacySession).
-- 0.58.0: durante cada print um fundo fixo e opaco (strata BACKGROUND, nível 0, filho de UIParent) cobre o mundo
-- atrás das janelas translúcidas; o HUD fica por cima dele. Sem isso a nota variava com o lugar do personagem.
-- Mostrado depois do ShotPrivacy.Hide e escondido junto com ele (restorePrivacy cobre fim, interrupção e falha).
local backdrop
local SHOT_BACKDROP = { .07, .07, .08 }
local function showBackdrop(status,notifications)
    if not backdrop then
        backdrop = CreateFrame("Frame", nil, UIParent)
        backdrop:SetFrameStrata("BACKGROUND")
        backdrop:SetFrameLevel(0)
        backdrop:SetAllPoints(UIParent)
        backdrop:EnableMouse(false)
        local fill = backdrop:CreateTexture(nil, "BACKGROUND")
        fill:SetAllPoints(backdrop)
        fill:SetColorTexture(SHOT_BACKDROP[1], SHOT_BACKDROP[2], SHOT_BACKDROP[3], 1)
        backdrop.fill = fill
    end
    -- Nas cenas das barras o fundo fica entre o HUD do jogo e as amostras próprias.
    backdrop:SetFrameStrata(notifications and "TOOLTIP" or status and "HIGH" or "BACKGROUND")
    backdrop:SetFrameLevel(notifications and 90 or 0)
    backdrop:Show()
end
local function hideBackdrop() if backdrop then backdrop:Hide() end end
local function restorePrivacy(current, scene, size)
    current = current or run
    hideBackdrop()
    if not current or not current.privacy then return end
    local session = current.privacy
    current.privacy = nil
    local ok, wrong = addon.ShotPrivacy.Restore(session, current.deps.Store)
    current.writer.Result({ scene = scene or "geral", textSize = size, check = "shot_restored", passed = ok,
        detail = not ok and ("não voltou: " .. table.concat(wrong, ", ")) or nil })
end
-- Isolamento do print (0.46.1): as outras janelas do NerdWow e a bolsa ficam transparentes só durante o print
-- (Window.Isolate, devolvidas por releaseIsolation); as janelas da Blizzard que atrapalham, pela mesma sessão do
-- ShotPrivacy. A interface fixa e a peça da cena ficam intactas.
local function releaseIsolation(current)
    current = current or run
    if not current or not current.isolation then return end
    local session = current.isolation
    current.isolation = nil
    if addon.Window and addon.Window.Release then pcall(addon.Window.Release, session) end
end
-- 0.54.0 (REGRA OBRIGATÓRIA de 19/12/2026; Dev/Tipografia.md, "Verificação no autoteste"): em toda cena com print,
-- antes dele, todo texto visível da superfície tem tamanho físico (FontAPI.Physical) de pelo menos o piso da escala
-- (Typography.MINIMUM), o corpo da escala não fica abaixo do corpo do Menu no mesmo tamanho de texto (text_floor), e
-- cada controle visível que recebe clique mede pelo menos Typography.CLICK × corpo nos dois lados (click_area).
local CLICKABLE = { Button = true, CheckButton = true, EditBox = true, Slider = true, ItemButton = true }
local function readability(scene, size, frame)
    local T, F = addon.Typography, addon.FontAPI
    if not frame or not T or not F or not F.Physical or not F.PixelsPerUnit then return end
    local _, height = GetPhysicalScreenSize()
    height = plain(height)
    if type(height) ~= "number" or height <= 0 then
        run.writer.Skip({ scene = scene, textSize = size, check = "text_floor", detail = "altura física indisponível" }); return
    end
    local percent = size or (run.deps.Settings.Read("textSize") or 100)
    local body, menu = T.PhysicalBody(height, percent), T.MenuBody(height, percent)
    local least = body * T.CLICK
    local texts, small, smallest, smallName = 0, 0, math.huge, nil
    local controls, tiny, tiniest, tinyName = 0, 0, math.huge, nil
    -- 0.55.1: text_contrast. Texto de exemplo dos campos (FontString.nerdHint, sobre o fundo do campo ou nerdContrastBg)
    -- e textos secundários (cor da tinta suave do tema, sobre a superfície da janela, Themes.Surface) com contraste de
    -- pelo menos Themes.CONTRAST_MIN (4,5:1), já com a opacidade do texto. A superfície de referência é a mais clara do
    -- vidro (pior caso para texto claro).
    local Th = addon.DialogueThemes
    local theme = Th and Th.Resolve(nil, nil, run.theme or addon.SelfTest.THEME_APPROVED)
    local hints, seconds, dim, dimmest, dimName = 0, 0, 0, math.huge, nil
    local function hex(r, g, b)
        local function c(v) return math.max(0, math.min(255, math.floor((tonumber(v) or 0) * 255 + .5))) end
        return string.format("%02x%02x%02x", c(r), c(g), c(b))
    end
    local function near(a, b)
        for i = 1, 5, 2 do if math.abs(tonumber(a:sub(i, i + 1), 16) - tonumber(b:sub(i, i + 1), 16)) > 3 then return false end end
        return true
    end
    local function contrast(part, value)
        if not theme or not Th.Contrast then return end
        local r, g, b, a = call(part, "GetTextColor")
        if type(r) ~= "number" then return end
        local color = hex(r, g, b)
        local bg
        if part.nerdHint then bg = part.nerdContrastBg or Th.FieldBackground(theme); hints = hints + 1
        elseif part.nerdContrastBg then bg = part.nerdContrastBg; seconds = seconds + 1
        elseif near(color, theme.inkSoft) then bg = Th.Surface(theme); seconds = seconds + 1
        else return end
        local ratio = Th.Contrast(Th.Effective(color, (a or 1) * (call(part, "GetEffectiveAlpha") or call(part, "GetAlpha") or 1), bg), bg)
        if ratio < Th.CONTRAST_MIN - .005 then
            dim = dim + 1
            if ratio < dimmest then dimmest, dimName = ratio, value end
        end
    end
    local function visible(object) return call(object, "IsVisible") == true and (call(object, "GetEffectiveAlpha") or 1) > 0 end
    local function walk(f)
        if not visible(f) then return end
        local kind = call(f, "GetObjectType")
        if CLICKABLE[kind] and call(f, "IsMouseEnabled") ~= false and call(f, "IsEnabled") ~= false then
            local w, h = call(f, "GetWidth"), call(f, "GetHeight")
            local ppu = F.PixelsPerUnit(f)
            if type(w) == "number" and type(h) == "number" and ppu and w > 0 and h > 0 then
                controls = controls + 1
                -- 0.55.0: a área de clique (GetHitRectInsets) conta, não só o desenho: o "×" pequeno pega o entorno.
                local left, right, top, bottom
                if type(f.GetHitRectInsets) == "function" then left, right, top, bottom = call(f, "GetHitRectInsets") end
                local side = addon.SelfTest.ClickSide(w, h, plain(left), plain(right), plain(top), plain(bottom)) * ppu
                if side < least - .5 then
                    tiny = tiny + 1
                    if side < tiniest then tiniest, tinyName = side, firstText(f) or kind end
                end
            end
        end
        for _, part in ipairs(list(f, "GetRegions")) do
            if call(part, "GetObjectType") == "FontString" and call(part, "IsVisible") == true then
                local value = call(part, "GetText")
                if type(value) == "string" and value ~= "" then
                    contrast(part, value)
                    local physical = F.Physical(part)
                    if physical then
                        texts = texts + 1
                        if physical < T.MINIMUM - .05 then
                            small = small + 1
                            if physical < smallest then smallest, smallName = physical, value end
                        end
                    end
                end
            end
        end
        for _, child in ipairs(list(f, "GetChildren")) do walk(child) end
    end
    walk(frame)
    result({ scene = scene, textSize = size, check = "text_floor", passed = addon.SelfTest.TextFloor(texts, small, body, menu),
        detail = string.format("%d textos%s; %d abaixo de %d px%s; corpo %.2f px, Menu %.2f px", texts,
            texts == 0 and " (cena sem texto: só o piso vale)" or "", small, T.MINIMUM,
            smallName and string.format(" (menor %.1f px: %s)", smallest, smallName:sub(1, 40)) or "", body, menu) })
    result({ scene = scene, textSize = size, check = "click_area", passed = tiny == 0,
        detail = string.format("%d controles; %d abaixo de %.1f px%s", controls, tiny, least,
            tinyName and string.format(" (menor %.1f px: %s)", tiniest, tostring(tinyName):sub(1, 40)) or "") })
    if theme then
        result({ scene = scene, textSize = size, check = "text_contrast", passed = dim == 0,
            detail = string.format("%d textos de exemplo, %d secundários; %d abaixo de %.1f:1%s", hints, seconds, dim, Th.CONTRAST_MIN,
                dimName and string.format(" (menor %.2f:1: %s)", dimmest, dimName:sub(1, 40)) or "") })
    end
end
local function scrollFrames(root, visit, visibleOnly, seen)
    if not root or seen[root] or (visibleOnly and call(root,"IsVisible")~=true) then return end
    seen[root]=true
    visit(root)
    for _,child in ipairs(list(root,"GetChildren")) do scrollFrames(child,visit,visibleOnly,seen) end
end

local function startScroll(frame, targets)
    local controls,seen={},{}
    local function add(name,read,write)
        local value=read()
        if value==nil then return end
        local expected=targets and targets[name] or 0
        controls[#controls+1]={name=name,read=read,expected=expected}
        if value~=expected then write(expected) end
    end
    local function visit(part)
        local managed=addon.Window.ScrollControls(part)
        for _,control in ipairs(managed or {}) do add(control.name,control.read,control.write) end
        if call(part,"GetObjectType")=="ScrollFrame" then
            for _,axis in ipairs({"Vertical","Horizontal"}) do
                if axis=="Horizontal" or not managed then
                    local get,set="Get"..axis.."Scroll","Set"..axis.."Scroll"
                    add(axis,function() return call(part,get) end,function(value) call(part,set,value) end)
                    if run.nativeScroll[part] then run.touchedScroll[part]=true end
                end
            end
        end
    end
    scrollFrames(frame,visit,true,seen)
    for _,part in ipairs(run.shotPart or {}) do scrollFrames(part,visit,true,seen) end
    return controls
end

local capture
-- Conta apenas o tempo em execução da corrotina. Esperas entre quadros ficam fora.
local function phase(label)
    if not run or not run.work then return end
    local clock=debugprofilestop()
    if run.workStart then
        local name=run.phase or "preparo"
        local row=run.work[name] or {0,0,0}
        local us=math.max(0,math.floor((clock-run.workStart)*1000+.5))
        row[1],row[2],row[3]=row[1]+1,row[2]+us,math.max(row[3],us)
        run.work[name]=row
    end
    run.phase=label
    run.workStart=clock
end
local function takeShot(scene, size, frame, scrollTargets)
    if not run then return end
    run.writer.ExpectShot()
    if type(global("Screenshot")) ~= "function" then
        result({scene=scene,textSize=size,check="screenshot",passed=false,detail="Screenshot indisponível. Captura não solicitada."})
        return
    end
    local scrolls = run.nativeScroll and startScroll(frame, scrollTargets)
    if addon.ReplacedFrames then
        local passed,detail,_,unknown=addon.ReplacedFrames.Audit()
        for _,item in ipairs(unknown or {}) do
            run.writer.Skip({scene=scene,check="native_unverifiable",detail=item})
        end
        result({scene=scene,textSize=size,check="replaced_off",passed=passed,detail=detail})
    end
    local current
    if addon.Window and addon.Window.Isolate then current, run.isolation = addon.Window.Isolate(frame) end
    if current and current.id~="aboutWindow" and current.id~="bookWindow" then
        local ok,why=addon.Window.Audit(current)
        result({scene=scene,textSize=size,check="window_structure",passed=ok,detail=why})
        if current.id=="bankOrganizer" or current.id=="mounts" or current.id=="qlog" or current.id=="economy" or current.id=="accountItems" then
            local counters,count=addon.Window.CounterAudit(current)
            result({scene=scene,textSize=size,check="counter_pills_inside",passed=counters and count>0,detail=tostring(count).." pílulas"})
        end
        if current.id=="bankOrganizer" then
            local icons,count=addon.BankOrganizerWindow.IconAudit()
            result({scene=scene,textSize=size,check="organizer_tab_icons",passed=icons and (scene~="organizador_mapa" or count>0),detail=tostring(count).." ícones de aba"})
        end
        -- 0.53.0: Bolsas e profissões também confere a escala física das fontes do cabeçalho e das linhas.
        if current.id=="accountItems" then
            local fonts=addon.Window.AccountAudit(current)
            result({scene=scene,textSize=size,check="account_font_scale",passed=fonts})
        end
        if current.id=="mounts" or current.id=="qlog" then
            local fonts,cards=addon.Window.AccountAudit(current)
            result({scene=scene,textSize=size,check="account_font_scale",passed=fonts})
            result({scene=scene,textSize=size,check="account_cards",passed=cards})
            local sequence,counts,contrast=addon.Window.AccountFlowAudit(current)
            result({scene=scene,textSize=size,check="account_detail_flow",passed=sequence})
            result({scene=scene,textSize=size,check="account_counts_fit",passed=counts})
            result({scene=scene,textSize=size,check="account_chip_contrast",passed=contrast})
        end
    end
    -- 0.56.2: o print de uma janela redimensionável sai no tamanho e na posição padrão (o do jogador fica guardado até o
    -- fim). Os extremos janelas_*_minimo e _maximo têm a conferência própria (resize_limits_default).
    if current and not scene:find("_minimo$") and not scene:find("_maximo$") then
        local expected = defaultPixelRect(current.id)
        if expected then
            local actual = pixelRect(frame)
            result({ scene = scene, textSize = size, check = "default_size", passed = rectDistance(actual, expected) <= DEFAULT_RECT_TOLERANCE,
                detail = "print " .. rectText(actual) .. ", padrão " .. rectText(expected) })
        end
    end
    -- 0.59.3: tamanho padrão das janelas da conta igual ao das referências aprovadas (só na tela e na escala delas).
    local reference = addon.SelfTest.REFERENCE_SIZES[scene .. "/" .. tostring(size)]
    if reference then
        local S = addon.SelfTest
        local width, height = GetPhysicalScreenSize()
        local actual = pixelRect(frame)
        if plain(width) ~= S.REFERENCE_SCREEN.width or plain(height) ~= S.REFERENCE_SCREEN.height then
            run.writer.Skip({ scene = scene, textSize = size, check = "reference_size",
                detail = "tela " .. tostring(plain(width)) .. "x" .. tostring(plain(height)) .. " diferente da referência 3440x1440" })
        elseif not run.scaleOutcome or run.scaleOutcome:find("^refused") then
            run.writer.Skip({ scene = scene, textSize = size, check = "reference_size",
                detail = "escala de referência não aplicada (" .. tostring(run.scaleOutcome) .. ")" })
        else
            local fits = actual ~= nil and math.abs(actual.width - reference[1]) <= 2 and math.abs(actual.height - reference[2]) <= 2
            result({ scene = scene, textSize = size, check = "reference_size", passed = fits,
                detail = "print " .. (actual and (actual.width .. "x" .. actual.height) or "sem medida") .. ", referência "
                    .. reference[1] .. "x" .. reference[2] .. " (tolerância 2 px)" })
        end
    end
    readability(scene, size, frame)
    capture(scene, size, frame, scrolls)
    releaseIsolation(run)
end
capture = function(scene, size, frame, scrolls)
    -- 0.55.1: sem lugar no relatório o print não é tirado; nenhum arquivo fica sem registro e a falha aparece aqui.
    if run.writer.ShotRoom and not run.writer.ShotRoom() then
        result({ scene = scene, textSize = size, check = "shots_recorded", passed = false,
            detail = "print não tirado: relatório cheio (limite " .. tostring(addon.SelfTest and addon.SelfTest.MAX_SHOTS or "?") .. ")" })
        return
    end
    local notifications = scene:find("^notificacoes") ~= nil
    -- O rastreador pode ficar atrás do menu translúcido conforme a posição dos cantos.
    local hideTracker = notifications or scene=="edicao" or scene=="menu_contexto"
    local session,why=addon.ShotPrivacy.Hide(run.deps.Store,{keepOwn=notifications,hideTracker=hideTracker,
        banks=run.deps.Banks,book=scene:find("^livro_")~=nil})
    if not session then
        result({ scene = scene, textSize = size, check = "shot_private", passed = false, detail = "não escondeu: " .. tostring(why) })
        return
    end
    run.privacy = session
    showBackdrop(scene:find("^conjuracao_")~=nil or scene:find("^placas_do_alvo_")~=nil or scene:find("^status_")~=nil or scene:find("^acoes_")~=nil or scene:find("^jogador_")~=nil or scene:find("^alvo_")~=nil,notifications)
    wait(API.PRIVACY_SETTLE)
    if not run or run.privacy ~= session then return end
    -- 0.55.1: dicas abertas pelo mouse durante a espera voltam ao alfa zero; daqui ao Screenshot() é uma execução só.
    addon.ShotPrivacy.Settle(session)
    local private, visible = addon.ShotPrivacy.Check(session)
    result({ scene = scene, textSize = size, check = "shot_private", passed = private,
        detail = not private and ("visível: " .. table.concat(visible, ", ")) or nil })
    if not private then restorePrivacy(run, scene, size); return end
    if notifications then
        local ok,clean,detail=pcall(addon.ShotPrivacy.CheckScene,frame,backdrop)
        result({scene=scene,textSize=size,check="notification_isolation",passed=ok and clean==true,
            detail=ok and detail or (not ok and tostring(clean) or nil)})
        if not ok or not clean then restorePrivacy(run,scene,size); return end
    end
    if addon.Window and addon.Window.Alone and not addon.Window.Alone(frame, run.shotPart) then
        result({scene=scene,textSize=size,check="window_isolation",passed=false,detail="Outra janela visível"})
        restorePrivacy(run,scene,size)
        return
    end
    if scrolls and #scrolls>0 then
        local wrong={}
        for _,control in ipairs(scrolls) do
            local position=control.read()
            if type(position)~="number" or math.abs(position-control.expected)>.5 then
                wrong[#wrong+1]=string.format("%s: %s, esperada %.1f",control.name,tostring(position),control.expected)
            end
        end
        result({scene=scene,textSize=size,check="scroll_start",passed=#wrong==0,detail=table.concat(wrong,"; ")})
    end
    local dated,stamp=pcall(date,"%m%d%y_%H%M%S")
    local at=now()
    if not dated or type(stamp)~="string" or not stamp:match("^%d%d%d%d%d%d_%d%d%d%d%d%d$") or not at then
        result({scene=scene,textSize=size,check="shot_stamp",passed=false,detail="Captura recusada por falta de carimbo local ou horário do servidor"})
        restorePrivacy(run,scene,size)
        return
    end
    -- Reservar antes de pedir ao cliente. A confirmação atualiza a mesma entrada,
    -- inclusive se a execução for interrompida durante a espera.
    local saved=run.writer.Shot({scene=scene,textSize=size,theme=run.theme,variant=run.variant,
        stamp=stamp,at=at,outcome="timeout",rect=pixelRect(frame),
        uiScale=addon.SelfTest.Scale(call(UIParent,"GetEffectiveScale")),
        interfaceScale=run.deps.Settings.Read("interfaceScale")})
    if not saved then restorePrivacy(run,scene,size); return end
    run.shotPending=true
    Screenshot()
    waitFor(function() return run.shotPending~=true end,SHOT_TIMEOUT)
    run.shotPending=nil
    restorePrivacy(run,scene,size)
    -- Mantém a cena estável e evita dois pedidos no mesmo segundo do nome do arquivo.
    wait(.85)
end
local function shot(...)
    phase("capturas")
    takeShot(...)
    phase("preparo")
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

local bankNotice, bankCovers, bankWatch = nil, {}, nil

local function bankFrames()
    local frames={}
    local function include(name,reason)
        local frame=global(name)
        local visible=call(frame,"IsVisible")
        if visible==nil then visible=call(frame,"IsShown") end
        if visible then frames[frame]=reason end
    end
    include("BankFrame","bank_click_bank")
    include("GuildBankFrame","bank_click_guild")
    include("NerdWowBankOrganizer","bank_click_bank")
    include("NerdWowAccountItems","bank_click_bags")
    include("NerdWowBagWindow","bank_click_bags")
    for _,name in ipairs(BAGS) do include(name,"bank_click_bags") end
    return frames
end

local function bankSelection()
    local frame=global("BankFrame")
    local panel=frame and (frame.BankPanel or call(frame,"GetBankPanel"))
    return call(frame,"GetActiveBankType"),call(panel,"GetSelectedTabID")
end

local function hideBankGuard()
    bankWatch=nil
    if bankNotice then
        bankNotice:Hide()
        bankNotice:UnregisterAllEvents()
    end
    for _,cover in pairs(bankCovers) do cover:Hide() end
end

local function updateBankGuard(elapsed)
    local watch=bankWatch
    if not watch or not run or run.done then return end
    if elapsed>0 then
        local cursor=global("GetCursorInfo")
        if cursor and plain(cursor())=="item" then return API.Abort("bank_cursor") end
        if watch.guild then
            if not run.bankProofActive then
                local tab=addon.AccountInventoryAPI.CurrentGuildTab()
                if type(tab)=="number" and tab>0 then
                    if watch.tab and tab~=watch.tab then return API.Abort("bank_guild_tab") end
                    watch.tab=tab
                end
            end
        else
            local kind,tab=bankSelection()
            if (kind and watch.kind and kind~=watch.kind) or (tab and watch.tab and tab~=watch.tab) then
                return API.Abort("bank_tab")
            end
            watch.kind,watch.tab=kind or watch.kind,tab or watch.tab
        end
    end
    local remaining=math.max(0,math.ceil(watch.duration-elapsed))
    if watch.remaining~=remaining then
        watch.remaining=remaining
        bankNotice.text:SetText(remaining>0 and string.format(addon.Text.selfTestBankNotice,remaining)
            or addon.Text.selfTestBankWaiting)
    end
    local targets=bankFrames()
    for target,cover in pairs(bankCovers) do
        if not targets[target] then cover:Hide() end
    end
    for target,reason in pairs(targets) do
        local cover=bankCovers[target]
        if not cover then
            cover=CreateFrame("Frame",nil,UIParent)
            cover:SetAllPoints(target)
            cover:SetFrameStrata("FULLSCREEN_DIALOG")
            cover:EnableMouse(true)
            cover:SetScript("OnMouseDown",function() API.Abort(reason) end)
            bankCovers[target]=cover
        end
        cover:Show()
    end
end

local function showBankGuard(guild)
    local kind,tab=bankSelection()
    if guild then
        tab=addon.AccountInventoryAPI.CurrentGuildTab()
        if type(tab)~="number" or tab<=0 then tab=nil end
    end
    bankWatch={guild=guild,kind=kind,tab=tab,
        duration=8,elapsed=0,nextUpdate=0}
    if not bankNotice then
        bankNotice=CreateFrame("Frame","NerdWowBankProofNotice",UIParent)
        bankNotice:EnableMouse(false)
        bankNotice:SetFrameStrata("DIALOG")
        bankNotice:SetPoint("TOP",UIParent,"TOP",0,-95)
        bankNotice:SetSize(660,40)
        bankNotice.text=bankNotice:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
        bankNotice.text:SetPoint("CENTER")
        bankNotice:SetScript("OnUpdate",addon.Performance.Wrap("SelfTest.OnUpdate",function(_,elapsed)
            local watch=bankWatch
            if not watch then return end
            watch.elapsed=watch.elapsed+elapsed
            if watch.elapsed>=watch.nextUpdate then
                watch.nextUpdate=watch.elapsed+.1
                updateBankGuard(watch.elapsed)
            end
        end,bankNotice))
        bankNotice:SetScript("OnEvent",addon.Performance.Wrap("SelfTest.OnEvent",function(_,event,region)
            local watch=bankWatch
            if not watch then return end
            if event=="GLOBAL_REGION_MOUSE_DOWN" then
                local targets=bankFrames()
                region=plain(region)
                while region do
                    if targets[region] then return API.Abort(targets[region]) end
                    region=call(region,"GetParent")
                end
            elseif (event=="GUILDBANKFRAME_CLOSED" and watch.guild) or (event=="BANKFRAME_CLOSED" and not watch.guild) then
                API.Abort("bank_closed")
            end
        end))
    end
    bankNotice:RegisterEvent("GLOBAL_REGION_MOUSE_DOWN")
    bankNotice:RegisterEvent("BANKFRAME_CLOSED")
    bankNotice:RegisterEvent("GUILDBANKFRAME_CLOSED")
    bankNotice:Show()
    updateBankGuard(0)
end

local function readTaintLog()
    local cvars = global("C_CVar")
    if type(cvars) ~= "table" or type(cvars.GetCVar) ~= "function" then return end
    local ok, value = pcall(cvars.GetCVar, "taintLog")
    return ok and tonumber(plain(value)) or nil
end
-- taintLog. A documentação lida (warcraft.wiki.gg, CVar_taintLog e C_CVar.SetCVar; CVarDocumentation
-- 12.1.5) não diz se a CVar é segura, nem se fica salva. A escrita usa só C_CVar.SetCVar, fora de
-- combate e nunca por /console. O resultado vale pela releitura, e uma recusa fica registrada no relatório.
local TAINT_ON = 1
-- Verdadeiro só nesta sessão de Lua: a CVar fica ligada até a recarga e só é restaurada na sessão seguinte.
local taintArmed = false
local function writeTaintLog(value)
    if addon.ConversationPlatform.InCombat() then return false, "combat" end
    local cvars = global("C_CVar")
    if type(cvars) ~= "table" or type(cvars.SetCVar) ~= "function" or type(cvars.GetCVar) ~= "function" then return false, "api" end
    if type(cvars.GetCVarInfo) == "function" then
        local ok, _, _, _, _, locked, _, readOnly = pcall(cvars.GetCVarInfo, "taintLog")
        if ok and (plain(readOnly) == true or plain(locked) == true) then return false, "read_only" end
    end
    local ok, accepted = pcall(cvars.SetCVar, "taintLog", tostring(value))
    if not ok then return false, "error" end
    if readTaintLog() ~= value then return false, plain(accepted) == true and "unchanged" or "rejected" end
    return true
end
-- 0.59.2: escala de referência (Diagnostics/SelfTest.lua, REFERENCE_UI_SCALE). As CVars useUiScale e uiScale são as
-- do jogo (a "Escala da interface" das Opções); a escrita usa só C_CVar.SetCVar, fora de combate, e vale pela
-- releitura. O original vai antes para NerdWow_SelfTest (HoldUiScale) e volta no fim, ou na sessão seguinte se o jogo
-- fechar no meio ou o fim cair em combate (API.ScaleSession).
local function readCVar(name)
    local cvars = global("C_CVar")
    if type(cvars) ~= "table" or type(cvars.GetCVar) ~= "function" then return nil end
    local ok, value = pcall(cvars.GetCVar, name)
    value = ok and plain(value) or nil
    return type(value) == "string" and value or nil
end
local function writeCVar(name, value)
    local cvars = global("C_CVar")
    if type(cvars) ~= "table" or type(cvars.SetCVar) ~= "function" then return false end
    if not pcall(cvars.SetCVar, name, value) then return false end
    local now = tonumber(readCVar(name) or "")
    return now ~= nil and math.abs(now - tonumber(value)) < .0005
end
local function effectiveScale() return addon.SelfTest.Scale(call(UIParent, "GetEffectiveScale")) end
-- Devolve a escala guardada; true se voltou (ou não havia nada), false e o motivo se não deu.
local function restoreUiScale(store, settings)
    local held = store and store.HeldUiScale and store.HeldUiScale()
    if not held then return true end
    if addon.ConversationPlatform.InCombat() then return false, "combat" end
    local ok = writeCVar("useUiScale", held.useUiScale)
    ok = writeCVar("uiScale", held.uiScale) and ok
    if settings and held.interfaceScale and settings.Read("interfaceScale") ~= held.interfaceScale then
        ok = pcall(settings.Set, "interfaceScale", held.interfaceScale) and ok
    end
    if ok then store.ReleaseUiScale("restored"); return true end
    return false, "refused"
end
-- Sessão seguinte a uma queda ou a um fim em combate: devolve a escala do jogador. Fora de combate e do autoteste.
function API.ScaleSession(store, settings)
    if not store or run or addon.ConversationPlatform.InCombat() then return end
    local ok, why = restoreUiScale(store, settings)
    if not ok and why ~= "combat" then
        addon.DiagnosticAPI.Record("interface", "self_test_scale_restore", "refused", { stage = "self_test" })
    end
end
-- 0.24.2: CVars do print guardadas por uma queda no meio do autoteste voltam ao valor original. Chamado com o
-- taintLog: na entrada no mundo, no fim do combate e no logout. Fora de combate e fora do autoteste.
function API.PrivacySession(store)
    if not store or run or addon.ConversationPlatform.InCombat() then return end
    addon.ShotPrivacy.Recover(store)
end
-- Chamado na entrada no mundo, no fim do combate e ao mudar a opção do livro.
function API.TaintLogSession(store, settings)
    if not store or run or addon.ConversationPlatform.InCombat() then return end
    local keep = settings ~= nil and settings.Read("taintLogAlways") == true
    if keep then
        local current = readTaintLog()
        if current ~= nil and current < TAINT_ON then writeTaintLog(TAINT_ON) end
    end
    if taintArmed then return end
    local original = store.HeldTaintLog()
    if original == nil then return end
    if keep then store.ReleaseTaintLog("kept"); return end
    store.ReleaseTaintLog(writeTaintLog(original) and "restored" or "failed")
end

-- O relatório vai para o disco no próximo /reload ou logout (o WoW grava SavedVariables só então). A janela é
-- um atalho: Recarregar grava agora; Fechar esconde a janela até o próximo pedido de autoteste.
local reloadDismissed = false
local function showReload(forced)
    if not reloadPending or not reloadWindow then return end
    if reloadDismissed and not forced then return end
    reloadDismissed = false
    reloadWindow:Show()
    addon.Wow.Print(contaminatedWriter and addon.Text.selfTestDirty or addon.Text.selfTestNext)
end
function API.ReloadPending() return reloadPending == true end
function API.InterfaceClosed()
    if not reloadPending or reminderQueued then return end
    reminderQueued = true
    addon.Performance.Timer("SelfTest.After2",C_Timer.After,0, function()
        reminderQueued = false
        showReload()
    end)
end

local function prepareReload()
    if reloadWindow then return end
    local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    frame:Hide()
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetPoint("CENTER")
    frame:SetSize(420, 168)
    frame:EnableMouse(true)
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    frame:SetBackdropColor(.14, .10, .07, 1)
    frame:SetBackdropBorderColor(.68, .51, .29, 1)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -18); title:SetText(addon.Text.selfTestReloadTitle)
    local message = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    message:SetPoint("TOPLEFT", 24, -49); message:SetPoint("TOPRIGHT", -24, -49)
    message:SetWordWrap(true)
    local close = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    close:SetSize(120, 28); close:SetPoint("BOTTOM", 70, 16)
    close:SetText(addon.Text.selfTestCloseButton)
    close:SetScript("OnClick", function() reloadDismissed = true; frame:Hide() end)
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(142, 28); button:SetPoint("BOTTOM", -70, 16)
    button:SetText(addon.Text.selfTestReloadButton)
    button:SetScript("OnClick", function()
        -- C_UI.Reload exige entrada física. Não chama em timer ou em finalização automática.
        if reloadPending then C_UI.Reload() end
    end)
    frame:SetScript("OnShow", function()
        message:SetText(contaminatedWriter and addon.Text.selfTestDirty or addon.Text.selfTestNext)
    end)
    reloadWindow = frame
end

-- Nomes da pilha são usados pelo leitor para atribuir apenas o taint destas chamadas.
local function NerdWowSelfTestOpenNativeBags()
    if addon.ConversationPlatform.InCombat() or type(global("OpenAllBags")) ~= "function" then return false end
    contaminatedWriter = run.writer
    contaminatedWriter.MarkContaminated(now())
    run.ownsNativeBags = true
    OpenAllBags()
    return true
end
local function NerdWowSelfTestCloseNativeBags()
    if addon.ConversationPlatform.InCombat() or type(global("CloseAllBags")) ~= "function" then return false end
    contaminatedWriter = run.writer
    contaminatedWriter.MarkContaminated(now())
    CloseAllBags()
    run.ownsNativeBags = false
    return true
end

local function cleanup()
    run.closing = true
    if addon.CenterFade then pcall(addon.CenterFade.Preview,nil) end
    if run.sceneUndo then pcall(run.sceneUndo) end
    if run.perfCleanup then run.perfCleanup() end
    if run.economyOpened then
        pcall(run.economyOpened.Toggle, false)
        run.economyOpened.UseFixture(nil)
        pcall(addon.CornersUI.CloseList, false)
    end
    if run.controller then pcall(run.controller.Close) end
    if run.ownsNativeBags then pcall(function() NerdWowSelfTestCloseNativeBags() end) end
    if addon.ChatUI and addon.ChatUI.Fixture() then addon.ChatUI.UseFixture(nil) end
    if run.professionOpened then
        pcall(run.professionOpened.Toggle,false)
        run.professionOpened.UseFixture(nil)
        run.professionOpened=nil
    end
    if run.bagsOpened then
        pcall(run.bagsOpened.SimulateCombatForTest, false)
        pcall(run.bagsOpened.Toggle, false)
        pcall(run.bagsOpened.UseFixture, nil)
        run.bagsOpened = nil
    end
    pcall(addon.EditMode.SetCursorSource, nil)
    if addon.EditMode.IsOpen() then pcall(addon.EditMode.Close) end
    pcall(addon.ConfigurationUI.Close)
    pcall(addon.ConfigurationUI.SetSampleProfileForTest, nil)
    pcall(addon.ConfigurationUI.SetSpecFixture, nil)
    -- Posições das peças do perfil em uso voltam como estavam (0.58.0: depois de desligar a camada do autoteste).
    pcall(addon.Window.UseTestLayer, nil)
    if run.pieces and run.deps.Profiles then pcall(run.deps.Profiles.SetPieces, run.pieces) end
    -- 0.59.2: o canto direito volta a acompanhar a barra de micro menu e bolsas real.
    if addon.CornersUI and addon.CornersUI.Schedule then pcall(addon.CornersUI.Schedule) end
    -- Configurações do usuário voltam ao valor salvo no início, chave por chave.
    local settings = run.deps.Settings
    for key, value in pairs(run.settings) do
        pcall(function() if settings.Read(key) ~= value then settings.Set(key, value) end end)
    end
    if addon.CenterFade then pcall(addon.CenterFade.Suspend,"test",false) end
    -- 0.56.2: a próxima abertura de cada janela relê o estado lembrado do jogador (winState devolvido acima), e não o
    -- que o autoteste deixou em memória.
    pcall(addon.Window.ForgetRecall)
    -- 0.56.3: a bolsa volta à marca de item novo do jogo.
    if addon.BagButtons and addon.BagButtons.UseNewItems then pcall(addon.BagButtons.UseNewItems, nil) end
    if addon.BagButtons and addon.BagButtons.UseSeenMemory then pcall(addon.BagButtons.UseSeenMemory, nil) end
    -- 0.57.0: o desempenho do Sobre volta às APIs do jogo.
    if addon.CornersUI and addon.CornersUI.UseAboutStatsSource then addon.CornersUI.UseAboutStatsSource(nil) end
    -- 0.59.2: a escala da interface do jogador volta (em combate fica guardada para API.ScaleSession).
    if run.scaleHeld then run.scaleBack, run.scaleWhy = restoreUiScale(run.deps.Store, run.deps.Settings) end
    for frame in pairs(run.touchedScroll or {}) do
        local original=run.nativeScroll[frame]
        if original.vertical~=nil then call(frame,"SetVerticalScroll",original.vertical) end
        if original.horizontal~=nil then call(frame,"SetHorizontalScroll",original.horizontal) end
    end
    for _,restore in ipairs(run.restoreScroll or {}) do pcall(restore) end
    for _,ui in ipairs(addon.UnitFrame and addon.UnitFrame.list or {}) do
        ui.TestCombat(false)
        pcall(ui.UseFixture,nil)
        pcall(ui.TestVisible,nil)
    end
    if addon.ActionBarsUI then addon.ActionBarsUI.TestCombat(false); pcall(addon.ActionBarsUI.UseFixture,nil) end
    if addon.StatusBarsUI then pcall(addon.StatusBarsUI.UseFixture,nil) end
    run.closing = false
end

-- Conta apenas a árvore mostrada. FontStrings contam no total de regiões e texturas têm coluna própria.
local function visibleWork(root, suspended)
    local frames,regions,textures,playing,loops=0,0,0,0,0
    local function groups(part)
        for _,group in ipairs(list(part,"GetAnimationGroups")) do
            if plain(group) and plain(group:IsPlaying()) then
                playing=playing+1
                if plain(group:GetLooping())~="NONE" then loops=loops+1 end
                if suspended then group:Pause(); suspended[#suspended+1]=group end
            end
        end
    end
    local function walk(frame)
        if not plain(frame) or not plain(frame:IsVisible()) or (plain(frame:GetEffectiveAlpha()) or 0)==0 then return end
        frames=frames+1; groups(frame)
        for _,part in ipairs(list(frame,"GetRegions")) do
            if plain(part) and plain(part:IsShown()) and (plain(part:GetAlpha()) or 0)>0 then
                regions=regions+1; groups(part)
                if plain(part:IsObjectType("Texture")) or plain(part:IsObjectType("MaskTexture")) then textures=textures+1 end
            end
        end
        for _,child in ipairs(list(frame,"GetChildren")) do walk(child) end
    end
    walk(root)
    return frames,regions,textures,playing,loops
end

local performanceSampler
local function performanceScene()
    local PERF=addon.SelfTest.PERFORMANCE
    local combat=addon.ConversationPlatform.InCombat
    local fps,clock=global("GetFramerate"),global("GetTimePreciseSec") or global("GetTime")
    if type(fps)~="function" or type(clock)~="function" or combat() then
        run.writer.Skip({scene="desempenho",check="fps",detail="FPS indisponível ou em combate"}); return
    end
    local W,Org,Inv,Bags=addon.BankOrganizerWindow,addon.BankOrganizerAPI,addon.AccountInventoryAPI,addon.BagsWindowUI
    local F=addon.SelfTestFixtures
    -- 0.59.0: Missões também nas abas Histórias e Conta (quarta posição: a aba).
    local windows={{"missoes",addon.QuestWindow,F.AccountQuests},{"missoes_historias",addon.QuestWindow,F.AccountQuests,2},
        {"missoes_conta",addon.QuestWindow,F.AccountQuests,3},{"colecoes",addon.CollectionsUI,F.AccountCollections},{"economia",addon.EconomyUI,F.Economy}}
    local settings=run.deps.Settings
    performanceSampler=performanceSampler or CreateFrame("Frame",nil,UIParent)
    local sampler=performanceSampler
    sampler:Hide()
    local profile
    local function stopSampling() addon.Performance.Pause(profile); sampler:SetScript("OnUpdate",nil); sampler:Hide() end
    local suspended={}
    local function resumeGroups()
        for _,group in ipairs(suspended) do if group:IsPaused() then group:Play() end end
        suspended={}
    end
    run.perfCleanup=function()
        run.perfCleanup=nil
        stopSampling()
        resumeGroups()
        W.EndIdleAudit(); W.Toggle(false); Org.UseSampleForTest(nil); Inv.UseStoreForTest(nil)
        for _,entry in ipairs(windows) do entry[2].Toggle(false); entry[2].UseFixture(nil) end
        if Bags then Bags.Toggle(false) end
        if addon.StatusBarsUI then addon.StatusBarsUI.UseFixture(false) end
    end
    settings.Apply({textSize=100,themeAuto=false,theme=addon.SelfTest.THEME_APPROVED})
    W.Toggle(false)
    for _,entry in ipairs(windows) do entry[2].Toggle(false) end
    local profiler,enum=global("C_AddOnProfiler"),global("Enum")
    local metric=enum and enum.AddOnProfilerMetric and enum.AddOnProfilerMetric.LastTime
    local read=profiler and profiler.GetAddOnMetric
    local baseline
    local function measureState(scene,root,organizer)
        wait(PERF.settle)
        local start=clock()
        local fpsSum,fpsMin,cpuSum,cpuMax,n,c=0,math.huge,0,0,0,0
        local cpuSamples={}
        local cpuReason="C_AddOnProfiler.LastTime indisponível"
        local cpuFault
        if organizer then W.BeginIdleAudit() end
        -- LastTime mede o addon inteiro. Os trechos internos são inclusivos e nunca somados a ele.
        profile=addon.Performance.Begin()
        sampler:SetScript("OnUpdate",addon.Performance.Wrap("SelfTest.OnUpdateAmostrador",function()
            if combat() or clock()-start>=PERF.seconds then stopSampling(); return end
            local f=plain(fps())
            if type(f)=="number" and f>0 then n=n+1; fpsSum=fpsSum+f; fpsMin=math.min(fpsMin,f) end
            if type(read)=="function" and metric~=nil then
                local ok,value=pcall(read,"NerdWow",metric)
                if not ok then
                    cpuReason="C_AddOnProfiler: "..tostring(value)
                    cpuFault=true
                    read=nil
                end
                local cpu=ok and plain(value)
                if type(cpu)=="number" and cpu>=0 then c=c+1; cpuSum=cpuSum+cpu; cpuMax=math.max(cpuMax,cpu); cpuSamples[c]=cpu end
            end
        end,sampler))
        sampler:Show()
        wait(PERF.seconds)
        stopSampling()
        if combat() then return false end
        local audit=organizer and W.EndIdleAudit()
        local frames,regions,textures,playing,loops=visibleWork(root)
        local average=n>0 and fpsSum/n or 0
        local cpu=c>0 and cpuSum/c or -1
        -- 0.54.0 (Dev/Medição-de-desempenho.md, "Critério de pico"): o pico que vale é o percentil 95 dos quadros
        -- medidos; um quadro isolado (coleta de lixo, carga da máquina) aparece no detalhe, mas não reprova.
        local peak=addon.SelfTest.Percentile(cpuSamples,addon.SelfTest.PERFORMANCE.peakPercentile) or 0
        local modules,active=addon.Performance.Stop(profile)
        profile=nil
        local recorded,reason=run.writer.Performance(scene,{average*100,n>0 and fpsMin*100 or 0,c>0 and cpu*1000 or -1,
            c>0 and peak*1000 or -1,frames,regions,textures,playing,loops,audit and audit.layouts or 0,n,c},modules,active)
        if not recorded then
            result({scene="desempenho",check=scene.."_record",passed=false,detail=reason})
        end
        local fpsOK,cpuOK,motionOK=addon.SelfTest.PerformanceBudget(average,baseline,c>0 and cpu or nil,peak,loops)
        result({scene="desempenho",check=scene.."_fps",passed=fpsOK,
            detail=string.format("FPS médio %.2f, base %.2f, queda máxima %.0f%%",average,baseline or average,PERF.drop*100)})
        if c>0 then
            result({scene="desempenho",check=scene.."_cpu",passed=cpuOK and not cpuFault,
                detail=cpuFault and cpuReason or string.format("média %.3f ms, p95 %.3f ms (pico isolado %.3f ms), limites %.1f/%.1f ms",
                    cpu,peak,cpuMax,PERF.average,PERF.peak)})
        else run.writer.Skip({scene="desempenho",check=scene.."_cpu",detail=cpuReason}) end
        result({scene="desempenho",check=scene.."_animacoes",passed=motionOK,detail=tostring(loops).." grupos em repetição"})
        baseline=baseline or average
        return true
    end
    if not measureState("base") then run.perfCleanup(); return end
    local actions=addon.ActionBarsUI
    if actions and actions.Surface() then
        settings.Set("actionRows","3")
        actions.UseFixture(F.Actions())
        local measured=measureState("bloco_central",actions.Surface().root)
        actions.UseFixture(nil)
        if not measured then run.perfCleanup(); return end
    end
    local status=addon.StatusBarsUI
    if status and status.Available() then
        local samples=F.StatusBars()
        status.UseFixture(samples[#samples-1])
        local measured=measureState("barras_status",status.Surface().root)
        status.UseFixture(false)
        if not measured then run.perfCleanup(); return end
    end
    local store,data=F.InventoryStore(now())
    Inv.UseStoreForTest(store,data.info)
    Org.UseSampleForTest(F.OrganizeMapSample())
    local scope,why=Org.Scope("warband","organize")
    if not scope then
        result({scene="desempenho",check="organizador_scope",passed=false,detail=tostring(why or "escopo indisponível")})
        run.perfCleanup(); return
    end
    Org.SetPlanForTest(addon.BankOrganizer.Plan(scope),scope)
    for _,section in ipairs({"mapa","aba","categorias","previa","exec"}) do
        if not W.Open(section) then
            result({scene="desempenho",check=section.."_opened",passed=false,detail="organizador não abriu"})
            run.perfCleanup(); return
        end
        if section=="categorias" then
            W.SetCategoryForTest("min")
            local surface=W.Surface()
            W.Scroll(surface.gridY-surface.scroll)
        end
        if not measureState(section,W.Surface().root,true) then run.perfCleanup(); return end
    end
    W.Open("categorias")
    local surface=W.Surface()
    surface.window.SetMotion(false,false)
    visibleWork(surface.root,suspended)
    if not measureState("sem_animacoes",surface.root,true) then run.perfCleanup(); return end
    resumeGroups()
    settings.Set("glassFrost","off")
    if not measureState("sem_fosco",surface.root,true) then run.perfCleanup(); return end
    W.Toggle(false)
    settings.Set("glassFrost",addon.DialogueThemes.Resolve(nil,nil,addon.SelfTest.THEME_APPROVED).glassFrost)
    for _,entry in ipairs(windows) do
        local UI=entry[2]
        UI.UseFixture(entry[3]())
        if not UI.Toggle(true) then
            result({scene="desempenho",check=entry[1].."_opened",passed=false,detail="janela não abriu"})
            run.perfCleanup(); return
        end
        if entry[4] then UI.SetTab(entry[4]) end
        if not measureState(entry[1],UI.Surface().root) then run.perfCleanup(); return end
        UI.Toggle(false); UI.UseFixture(nil)
    end
    -- 0.54.0: Bolsas e profissões parada, com as casas seguras reais (dados do próprio personagem, sem print) nas
    -- abas Bolsas e Itens; o mesmo orçamento das outras janelas, e nenhuma animação em repetição.
    if Bags and Bags.Toggle then
        Bags.UseFixture(nil)
        Inv.UseStoreForTest(nil)
        for _,tab in ipairs({"bags","items","professions"}) do
            if Bags.Toggle(true,tab) then
                local name=tab=="bags" and "bolsas" or tab=="items" and "itens" or "profissoes"
                -- 0.55.0 (Dev/Medição-de-desempenho.md, "Bolsa no autoteste"): parada, a bolsa não se redesenha. Os pedidos
                -- de dados da primeira abertura assentam antes (settle); depois, nenhum Refresh durante a medição.
                if tab=="professions" or tab=="items" then
                    local ready=waitFor(function() return Bags.Surface().professionModel~=nil end,20)
                    result({scene="desempenho",check=name.."_ready",passed=ready==true})
                end
                wait(PERF.settle)
                local before=Bags.Surface()
                local refreshes,skipped=before.refreshes or 0,before.skipped or 0
                if not measureState(name,Bags.Surface().root) then run.perfCleanup(); return end
                local after=Bags.Surface()
                local redraws=(after.refreshes or 0)-refreshes
                result({scene="desempenho",check=name.."_redesenhos",passed=redraws==0,
                    detail=string.format("%d redesenhos em %.1f s parada (%d eventos sem mudança ignorados)",redraws,
                        PERF.settle+PERF.seconds,(after.skipped or 0)-skipped)})
            else run.writer.Skip({scene="desempenho",check=(tab=="bags" and "bolsas" or tab=="items" and "itens" or "profissoes").."_fps",detail="janela não abriu"}) end
        end
        Bags.Toggle(false)
    end
    run.perfCleanup()
end

local function recordBank(writer,kind,issues,proof)
    issues=addon.Text.selfTestReasons[issues] or issues
    local evidence={
        string.format("movimentos tentados: %d, confirmados: %d, junções revertidas: %d",proof and proof.attempted or 0,proof and proof.moves or 0,proof and proof.merges or 0),
        string.format("divergências observadas em espaços: %d, em contagens: %d",proof and proof.slotsChanged or 0,proof and proof.countsChanged or 0),
        string.format("quadro medido: %.1f ms",proof and proof.maxMs or 0),
        "motivo: "..(issues or proof and proof.moves==0 and "não havia caso" or "concluído"),
        proof and proof.freeLabel or nil,
    }
    if kind=="bando" and proof then
        evidence[#evidence+1]=string.format("atualizações da aba do Bando: %d; das bolsas ou do banco: %d",
            proof.accountSignal,proof.signal)
    end
    writer.BankEvidence(evidence)
    if addon.SentinelAPI and addon.SentinelAPI.BankProof then
        addon.SentinelAPI.BankProof(kind,not issues and proof and proof.moves>0,evidence)
    end
end

function API.BankRefused(store,code)
    if not (store and addon.BankProof) then return end
    local label=addon.Text.selfTestReasons[code] or code
    for _,kind in ipairs(addon.BankProof.Kinds()) do
        local writer=store.Begin({version=addon.Wow.Version(),startedAt=now(),bankKind=kind})
        writer.Result({scene="autoteste_bancos",check="recusa",passed=false,detail=label})
        recordBank(writer,kind,label)
        writer.Finish(nil,now())
    end
end

local function finish(reason)
    if not run or run.done then return end
    run.done = true
    local current = run
    if current.deps.Banks and addon.BankProof then
        hideBankGuard()
        if not current.bankRecorded then
            recordBank(current.writer,current.bankKind,current.bankIssue or reason,current.bankResult or addon.BankProof.Stop(reason))
        end
        if reason then
            for index=(current.bankIndex or 1)+1,#current.bankKinds do
                local kind=current.bankKinds[index]
                local info=current.info
                info.bankKind=kind
                local writer=current.deps.Store.Begin(info)
                local label="interrompido antes da prova ("..(addon.Text.selfTestReasons[reason] or reason)..")"
                writer.Result({scene="autoteste_bancos",check="recusa",passed=false,detail=label})
                recordBank(writer,kind,label)
                writer.Finish(reason,now())
            end
        end
    end
    pcall(releaseIsolation, current)
    pcall(restorePrivacy, current, "geral")
    local cleaned = current.deps.Banks or pcall(cleanup)
    guard(false)
    local mismatched = {}
    for key, value in pairs(current.settings) do
        local ok, restored = pcall(current.deps.Settings.Read, key)
        if not ok or restored ~= value then mismatched[#mismatched + 1] = key end
    end
    current.writer.Result({ scene = "geral", check = "settings_restored", passed = cleaned and #mismatched == 0,
        detail = #mismatched > 0 and ("divergentes: " .. table.concat(mismatched, ", ")) or nil })
    -- 0.56.2: posição, tamanho (camada das peças) e winState do jogador voltam exatamente como estavam, também depois
    -- de uma interrupção.
    if not current.deps.Banks and current.pieces and current.deps.Profiles then
        local ok, pieces = pcall(current.deps.Profiles.Pieces)
        local okState, state = pcall(current.deps.Settings.Read, "winState")
        local piecesBack = ok and same(pieces, current.pieces)
        local stateBack = okState and state == current.settings.winState
        current.writer.Result({ scene = "geral", check = "windows_restored", passed = cleaned and piecesBack and stateBack,
            detail = not (piecesBack and stateBack) and ((piecesBack and "" or "posição ou tamanho divergente; ")
                .. (stateBack and "" or "winState divergente")) or nil })
    end
    -- 0.59.2: useUiScale, uiScale e a Escala da interface do NerdWow exatamente como o jogador tinha. Em combate a
    -- devolução espera o fim do combate (API.ScaleSession) e a verificação diz isso.
    if current.scaleHeld then
        local o = current.scaleOriginal
        local use, scale = readCVar("useUiScale"), tonumber(readCVar("uiScale") or "")
        local back = use == o.useUiScale and scale ~= nil and math.abs(scale - tonumber(o.uiScale)) < .0005
        current.writer.Result({ scene = "geral", check = "ui_scale_restored", passed = back and current.scaleBack == true,
            detail = string.format("jogador useUiScale %s, uiScale %s; agora %s, %s%s", o.useUiScale, o.uiScale, tostring(use),
                tostring(scale), current.scaleWhy == "combat" and " (em combate: volta no fim do combate)" or "") })
    end
    current.writer.Result({ scene = "geral", check = "journal_untouched", passed = current.blockedWrites == 0,
        detail = current.blockedWrites > 0 and string.format("%d escritas bloqueadas", current.blockedWrites) or nil })
    if current.writer.JournalEvidence and addon.JournalLoot then current.writer.JournalEvidence(addon.JournalLoot.Status()) end
    if current.actionAudit and addon.NativeActions and addon.NativeActions.LastRegistration then
        local source=addon.NativeActions.LastRegistration()
        if source then current.writer.NativeRegistration(source) end
    end
    if current.actionAudit then
        current.writer.Result({scene="bloco_central",check="taint_clean",passed=current.actionAudit.ok and not current.blockedAction,
            detail=current.blockedAction or current.actionAudit.detail})
    end
    if addon.Schema and not reason then
        if current.work then current.writer.Work(current.work) end
        local total,ok,sizes=addon.database.Size()
        current.writer.Result({scene="geral",check="savedvariables_size",passed=ok,
            detail="Estimativa em bytes "..total.." / "..sizes})
    end
    local status = current.writer.Finish(reason, now())
    local summary = current.writer.Summary()
    run = nil
    -- Avisos reais que chegaram durante o autoteste (seguros fora das cenas) voltam para a pilha.
    if addon.NotificationsUI and addon.NotificationsUI.ReleaseHeld then pcall(addon.NotificationsUI.ReleaseHeld) end
    reloadPending = true
    if current.deps.Banks and not contaminatedWriter then
        if reloadWindow then reloadWindow:Hide() end
    else showReload() end
    addon.Wow.Print("O addon não pode ler taint.log. Após /reload, confira o registro da rodada com Tools\\Read-NerdWowSelfTest.ps1.")
    if summary.shotProblem then addon.Wow.Print(summary.shotProblem) end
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
    if run.work then run.workStart=debugprofilestop() end
    local ok, fault = coroutine.resume(run.co)
    if run and run.work then phase(run.phase); run.workStart=nil end
    inStep = false
    if not run or run.token ~= token then return end
    if not ok then
        addon.DiagnosticAPI.Record("interface", "self_test_failed", addon.DiagnosticAPI.Capture(fault), { stage = "self_test" })
        result({ scene = "geral", check = "internal_error", passed = false,
            detail = not run.deps.Banks and type(fault) == "string" and fault or "erro interno" })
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

-- window (0.23.1, opcional): Window.Parts() da moldura da Identidade; o texto precisa caber no conteúdo útil de cada parte.
local function measure(scene, size, root, paper, expect, window, scrollTargets)
    if run.nativeScroll then startScroll(root, scrollTargets) end
    local windowParts = window and addon.LayoutCheck.WindowParts(window) or nil
    local records, total, forbidden = API.Collect(root, paper, windowParts)
    result({scene=scene,textSize=size,check="no_mockup_text",passed=not forbidden})
    local screen = rectOf(UIParent) or { left = 0, bottom = 0, width = 0, height = 0 }
    screen.left, screen.bottom = 0, 0
    local windowArea
    if windowParts then
        windowArea = {}
        for frame, name in pairs(windowParts) do if call(frame, "IsVisible") == true then windowArea[name] = rectOf(frame) end end
    end
    local failures = addon.LayoutCheck.Evaluate(records, { screen = screen, paper = paper and rectOf(paper) or nil, window = windowArea }) or {}
    if total > #records then result({ scene = scene, textSize = size, check = "layout_limit", passed = false,
        detail = string.format("%d de %d regiões", #records, total) }) end
    for _, failure in ipairs(failures) do
        result({ scene = scene, textSize = size, check = failure.check, region = failure.region, detail = failure.detail, passed = false })
    end
    if #failures == 0 then result({ scene = scene, textSize = size, check = "layout", passed = true }) end
    if expect then expect(records) end
    if scene:find("^chat_") or scene=="organizador_mapa" or scene=="organizador_categorias" or scene=="missoes_registro" or scene=="colecoes_montarias"
        or scene=="missoes_historias" or scene=="missoes_conta"
        or scene=="economia_personagem" or scene:find("^bolsas_") or scene=="itens_lista" or scene=="profissoes_lista" then
        local active,owners=0,{}
        -- 0.59.1: o detalhe nomeia os quadros com OnUpdate (GetDebugName), para a falha apontar a origem.
        local function audit(frame)
            if call(frame,"IsVisible")==false then return end
            if call(frame,"GetScript","OnUpdate") then
                active=active+1
                if #owners<3 then owners[#owners+1]=tostring(call(frame,"GetDebugName") or call(frame,"GetName") or "sem nome") end
            end
            for _,child in ipairs(list(frame,"GetChildren")) do audit(child) end
        end
        local clock=rawget(_G,"debugprofilestop")
        local start=clock and clock()
        audit(root)
        local elapsed=start and clock()-start or 0
        local organizer=scene:find("^organizador_") and addon.BankOrganizerWindow
        local cost,layouts,budget=0,0,.2
        if organizer and organizer.BeginIdleAudit and clock then
            organizer.BeginIdleAudit()
            for _=1,10 do wait(0) end
            local measured=organizer.EndIdleAudit()
            cost,layouts,budget=measured.totalMs/10,measured.layouts,organizer.IDLE_BUDGET_MS
            active,owners=0,{}; audit(root)
        end
        result({scene=scene,textSize=size,check="idle_budget",passed=active==0 and layouts==0 and cost<budget,
            detail=string.format("%d OnUpdate visíveis%s; %d redesenhos; %.3f ms/quadro (orçamento %.1f); inspeção %.3f ms",active,
                #owners>0 and " ("..table.concat(owners,", ")..")" or "",layouts,cost,budget,elapsed)})
    end
end

-- Usa as mesmas preferências da prévia ao vivo e a mesma proteção de chat, nomes e placas dos demais prints.
local function frostShots(scene, size, root, frame, window)
    if window and window.Parts then window=window.Parts() end
    if size ~= 100 or not window or not window.glass then return end
    local settings = run.deps.Settings
    local saved = settings.Read("glassFrost")
    for _, variant in ipairs({ {"leve", "light"}, {"forte", "strong"} }) do
        local id = scene .. "_fosco_" .. variant[1]
        settings.Set("glassFrost", variant[2]); wait(API.SETTLE)
        local bounds, frost = rectOf(frame), rectOf(window.frost, frame)
        local inside = bounds and frost and call(frame, "IsVisible") == true and call(window.frost, "IsShown") == true
            and frost.width > 0 and frost.height > 0
            and frost.left >= bounds.left and frost.bottom >= bounds.bottom
            and frost.left + frost.width <= bounds.left + bounds.width and frost.bottom + frost.height <= bounds.bottom + bounds.height
        result({ scene = id, textSize = size, check = "glass_frost", passed = inside == true,
            detail = not inside and "textura do fosco ausente ou fora da moldura" or nil })
        measure(id, size, root, nil, nil, window)
        shot(id, size, frame)
    end
    settings.Set("glassFrost", saved)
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
local function anyNativeBag()
    local isOpen = global("IsAnyBagOpen")
    return type(isOpen) == "function" and plain(isOpen()) == true or #addon.NativeBags.Rects() > 0
end
-- 0.53.0: só as bolsas da Blizzard visíveis na tela. A aba Bolsas do NerdWow entra em NativeBags.Rects (o comércio abre
-- ao lado dela) e IsAnyBagOpen continua verdadeiro com as bolsas padrão abertas no quadro escondido: nenhum dos dois
-- prova que a bolsa padrão apareceu.
local function blizzardBagVisible()
    for _, r in ipairs(addon.NativeBags.Rects()) do
        if r.name ~= addon.NativeBags.REPLACEMENT then return true end
    end
    return false
end

local function merchantChecks(scene, size, before, surface, prepared)
    local function record(check, passed, detail)
        result({ scene = scene.id, textSize = size, check = check, passed = passed, detail = detail })
    end
    local nativeRects, nativeRoots = addon.NativeBags.Rects(), {}
    local controls, controlFrames = addon.NativeBags.Controls(), {}
    for _, control in ipairs(controls) do controlFrames[#controlFrames + 1] = control.frame end
    for _, rect in ipairs(nativeRects) do nativeRoots[#nativeRoots + 1] = global(rect.name) end
    local measured = prepared and surface ~= nil and #nativeRects > 0
    local failed = expectHUD(scene.id, size, before.bags, not scene.nativeBags)
    local seen = {}
    for _, rect in ipairs(nativeRects) do seen[rect.name] = true end
    for name, state in pairs(before.bags) do
        if state.shown and state.alpha > .05 then
            local alpha = call(global(name), "GetEffectiveAlpha")
            if not seen[name] or alpha and (scene.nativeBags and alpha <= .05 or not scene.nativeBags and alpha > .05) then
                failed[#failed + 1] = name
            end
        end
    end
    local missing = not prepared and "abertura nativa sem retângulos" or not measured and "cena sem bolsas mensuráveis" or nil
    record(scene.nativeBags and "bags_visible" or "bags_hidden", measured and #failed == 0,
        missing or table.concat(failed, ", "))
    if scene.nativeBags then
        local paper = surface and rectOf(surface.paper)
        local touching = {}
        for _, bag in ipairs(nativeRects) do if overlaps(bag, paper) then touching[#touching + 1] = bag.name end end
        record("bags_clear", measured and paper ~= nil and #touching == 0,
            missing or (not paper and "pergaminho sem medida") or table.concat(touching, ", "))
    end
    local parts = run.deps.Effects.ShieldParts()
    local blockers, names = {}, {}
    local function block(frame, label)
        if not frame then return end
        blockers[#blockers + 1] = frame; names[frame] = label
    end
    for index, part in ipairs(parts) do block(part, "escudo " .. index) end
    if surface then
        block(surface.root, "conversa")
        if surface.paper then names[surface.paper] = "pergaminho" end
    end
    block(addon.ConfigurationUI.Surface(), "livro")
    block(run.deps.MinimapSurface(), "botão do minimapa")
    local solo = addon.BagWindow.Surface and addon.BagWindow.Surface()
    if solo then block(solo.root, "Bolsas e profissões") end
    local clickable, detail
    if measured then
        -- 0.59.3: com a aba Bolsas fictícia, as casas desenhadas dela são os botões de item da verificação.
        local itemSet
        if scene.fixtureBags then
            local bags = addon.BagsWindowUI and addon.BagsWindowUI.Surface() or {}
            itemSet = {}
            for _, cell in ipairs(bags.cellButtons or {}) do itemSet[cell] = true end
        end
        clickable, detail = API.CheckClicks(scene.nativeBags and nativeRoots or { surface.paper }, blockers,
            { global("UIParent") }, names, scene.nativeBags and controlFrames or nil, itemSet)
    end
    record("bags_clickable", clickable, missing or detail)
    -- Vão esperado: bolsas e controles que saem da borda (NativeBags.ClickRects, o mesmo do Cinematic).
    local expectedHole = scene.nativeBags and addon.NativeBags.ClickRects() or {}
    local exact = measured and API.CheckShield(rectOf(UIParent), expectedHole, parts)
    record("bags_shield", exact, missing or (not exact and "escudo difere da união dos retângulos esperados") or nil)
end

-- 0.59.2: a bolsa ao lado da loja na cena vendedor é a aba Bolsas do NerdWow com a composição fictícia do autoteste
-- (SelfTestFixtures.Bags, com o comércio aberto), nunca as bolsas reais do personagem: o print não muda com o
-- inventário. A aba conta como bolsa visível (NativeBags.REPLACEMENT): a loja abre ao lado dela e o escudo deixa o vão,
-- como com as bolsas da Blizzard. Nada de OpenAllBags: a cena não marca mais a execução como contaminada.
local fixtureIcons
local function fixtureBagsBeside()
    local UI = addon.BagsWindowUI
    -- Mesma condição da cena bolsas: sem a aba Bolsas neste cliente, a cena registra a abertura sem bolsa mensurável.
    if not UI or not UI.UseFixture or not addon.BagWindow or not global("C_Container") or type(global("CreateFrame")) ~= "function"
        or addon.ConversationPlatform.InCombat() then return false end
    if blizzardBagVisible() then NerdWowSelfTestCloseNativeBags(); wait(API.SETTLE) end
    local fixture = addon.SelfTestFixtures.Bags()
    fixture.merchant = true
    fixtureIcons(fixture.info, "vendedor")
    run.bagsOpened = UI
    UI.UseFixture(fixture)
    UI.Toggle(true, "bags"); UI.SetPlace("bags", fixture.me.guid)
    -- 0.59.3: a aba faz parte da cena: o isolamento do print (window_isolation) não a conta como outra janela.
    local surface = UI.Surface()
    run.shotPart = surface and surface.root and { surface.root } or nil
    return waitFor(function()
        for _, rect in ipairs(addon.NativeBags.Rects()) do if rect.name == addon.NativeBags.REPLACEMENT then return true end end
        return false
    end, 3)
end
local function viewScene(scene)
    local deps, F = run.deps, addon.SelfTestFixtures
    useBag(scene)
    for sizeIndex, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme = useTheme()
        local prepared
        if scene.merchant then
            if scene.fixtureBags then
                deps.Settings.Apply({textSize=size,themeAuto=false,theme=theme,bagView="bag",bagSort="pos",
                    bagSlotSize=100,bagEmpty=true,bagItemLevel=true,bagNewItems=true,bagJunkMark=true})
                prepared = fixtureBagsBeside()
            else
                if anyNativeBag() then NerdWowSelfTestCloseNativeBags() end
                prepared = NerdWowSelfTestOpenNativeBags() and waitFor(function() return #addon.NativeBags.Rects() > 0 end, 3)
            end
        end
        local before = { hud = snapshot(HUD), bags = snapshot(BAGS) }
        local model = scene.model()
        local preferences = deps.Settings.Get(); preferences.textSize = size
        preferences.themeAuto = false; preferences.theme = theme
        local controller = addon.ConversationController.New({ GetModel = function() return run and model or nil end,
            IsEnabled = function() return run ~= nil end, GetPreferences = function() return preferences end,
            Prepare = function(value)
                if value.kind == "merchant" then
                    local view, code = addon.MerchantPresentation.Build(value)
                    if not view then return nil, code end
                    -- Mesma regra da composição (Bootstrap): o pergaminho abre ao lado da bolsa visível (0.53.0: sem a
                    -- coluna da bolsa de pergaminho).
                    view.bagPreferences = deps.Settings.Get()
                    view.nativeBags = true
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
            checkTheme(scene.id, size, surface.theme)
            if scene.paper then
                result({ scene = scene.id, textSize = size, check = "paper_visible", passed = call(surface.paper, "IsVisible") == true })
            end
            measure(scene.id, size, surface.root, scene.paper and surface.paper or nil, function(records)
                if not scene.merchant then return end
                local found = false
                for _, record in ipairs(records) do if record.name == addon.LayoutCheck.Label("texto", addon.Text.bagTitle) then found = true end end
                result({ scene = scene.id, textSize = size, check = "bag_column", passed = found == not scene.nativeBags,
                    detail = scene.nativeBags and "coluna da bolsa visível com a bolsa desligada" or "coluna da bolsa ausente" })
            end)
            shot(scene.id, size, surface.root)
        end
        if scene.hud then
            local failed = expectHUD(scene.id, size, before.hud, true)
            result({ scene = scene.id, textSize = size, check = "hud_hidden", passed = opened and #failed == 0,
                detail = table.concat(failed, ", ") })
        end
        if scene.merchant then merchantChecks(scene, size, before, opened and surface or nil, prepared) end
        run.closing = true; controller.Close(); run.closing = false
        local closed = waitFor(function()
            local value = addon.ConversationView.Surface()
            return not (value and call(value.root, "IsVisible"))
                and #expectHUD(scene.id, size, before.hud, false) == 0 and #expectHUD(scene.id, size, before.bags, false) == 0
        end, 4)
        result({ scene = scene.id, textSize = size, check = "closed_restored", passed = closed,
            detail = not closed and table.concat(expectHUD(scene.id, size, before.hud, false), ", ") or nil })
        -- Nenhum registro de recuperação da câmera fica para trás: o fechamento normal apaga o do disco e a volta
        -- termina. Se sobrar, a volta imediata o desfaz antes da próxima cena.
        local pending = deps.Effects.RecoveryPending
        if pending then
            local clear = waitFor(function() return not pending() end, 3)
            result({ scene = scene.id, textSize = size, check = "camera_recovery_clear", passed = clear,
                detail = not clear and "registro de recuperação da câmera ficou gravado" or nil })
            if not clear then pcall(deps.Effects.Leave, true) end
        end
        run.controller = nil
        if scene.merchant and scene.fixtureBags and run.bagsOpened then
            run.bagsOpened.Toggle(false); run.bagsOpened.UseFixture(nil); run.bagsOpened = nil
        end
        if scene.fixtureBags then run.shotPart = nil end
        if scene.merchant and run.ownsNativeBags then NerdWowSelfTestCloseNativeBags() end
    end
    run.variant = nil; run.theme = nil
end

-- Livro de Configurações (janela da Tela 2). Cenas livro_general, livro_cards (um capítulo "em breve"),
-- livro_themes e livro_profiles com print no Nerdistórias, nos três tamanhos de texto, comparadas com a Tela 2.
-- Depois, os seis temas aguardando revisão só na geometria, sem print: o livro continua aberto e cada tema mede
-- um capítulo num tamanho, em rodízio (os seis cobrem os quatro capítulos e os três tamanhos). A moldura
-- (Componentes-visuais.md) é conferida dentro da tela, com o vidro só no Nerdistórias.
local BOOK_CHAPTERS = { "general", "cards", "themes", "profiles", "character", "center", "pet", "stance", "visibility", "chat" }
local function bookScene(scene)
    local deps, UI = run.deps, addon.ConfigurationUI
    local function frameCheck(size, theme)
        local view = UI.View and UI.View()
        local parts = view and view.Parts and view.Parts() or {}
        local window = parts.window or {}
        local screen = rectOf(UIParent) or { width = 0, height = 0 }
        local rect = window.frame and rectOf(window.frame)
        local inside = rect ~= nil and rect.left >= -1 and rect.bottom >= -1 and rect.left + rect.width <= screen.width + 1
            and rect.bottom + rect.height <= screen.height + 1
        local glass = window.glass == true
        result({ scene = scene.id, textSize = size, check = "window_frame", passed = inside and glass == (theme == "nerdistorias"),
            detail = not rect and "moldura sem retângulo" or not inside and "moldura fora da tela"
                or glass ~= (theme == "nerdistorias") and "vidro fora do tema Nerdistórias" or nil })
        -- ADR-020: o livro abre no lugar e no tamanho do mockup, com qualquer posição do chat e das barras do jogo.
        local expected = addon.WindowLayout.Window(screen.width, screen.height)
        if rect and expected then
            local left, top = rect.left, screen.height - rect.bottom - rect.height
            local placed = math.abs(left - expected.x) <= 1 and math.abs(top - expected.top) <= 1
                and math.abs(rect.width - expected.width) <= 1 and math.abs(rect.height - expected.height) <= 1
            result({ scene = scene.id, textSize = size, check = "window_place", passed = placed,
                detail = not placed and string.format("%.0f,%.0f %.0f×%.0f, previsto %.0f,%.0f %.0f×%.0f", left, top, rect.width, rect.height,
                    expected.x, expected.top, expected.width, expected.height) or nil })
        end
        return parts.theme
    end
    local function isOpen() local root = UI.Surface(); return root and call(root, "IsVisible") == true end
    local function bookWindow()
        local view = UI.View and UI.View()
        return view and view.Parts and view.Parts().window or nil
    end
    local function close(size)
        UI.Close()
        local closed = waitFor(function() return not isOpen() end, 3)
        result({ scene = scene.id, textSize = size, check = "closed_restored", passed = closed })
    end
    local openedOnce = false
    for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme = useTheme()
        deps.Settings.Set("textSize", size); deps.Settings.Set("themeAuto", false); deps.Settings.Set("theme", theme)
        UI.SetSpecFixture("off")
        local opened = UI.Open() and waitFor(isOpen, 3)
        result({ scene = scene.id, textSize = size, check = "opened", passed = opened == true })
        if opened then
            openedOnce = true
            frameCheck(size, theme)
            for _, chapter in ipairs(BOOK_CHAPTERS) do
                -- As outras cenas usam o bloco sem as abas de mascote e de posturas. As páginas delas mostram o padrão.
                local bar=chapter=="pet" and "petBar" or chapter=="stance" and "stanceBar"
                if bar then deps.Settings.Set(bar,"on") end
                UI.Select(chapter); wait(API.SETTLE * 3)
                local window=bookWindow()
                measure(scene.id .. "_" .. chapter, size, UI.Surface(), nil, nil, window)
                if window and window.frame then
                    shot(scene.id .. "_" .. chapter, size, window.frame)
                else
                    result({scene=scene.id.."_"..chapter,textSize=size,check="screenshot",passed=false,detail="moldura indisponível"})
                end
                if bar then deps.Settings.Set(bar,"off") end
            end
            for _,mode in ipairs({"on","pending"}) do
                UI.SetSpecFixture(mode)
                UI.Select("profiles")
                wait(API.SETTLE * 3)
                local window=bookWindow()
                local id="livro_profiles_"..mode
                measure(id,size,UI.Surface(),nil,nil,window)
                if window and window.frame then
                    shot(id,size,window.frame)
                else
                    result({scene=id,textSize=size,check="screenshot",passed=false,detail="moldura indisponível"})
                end
            end
            UI.SetSpecFixture(nil)
            if size == 100 then
                UI.SetSampleProfileForTest("Perfil de exemplo")
                UI.Select("general"); wait(API.SETTLE * 3)
                local window = bookWindow()
                if window then frostShots("livro", size, UI.Surface(), window.frame, window) end
                UI.SetSampleProfileForTest(nil)
            end
        end
        close(size)
        UI.SetSpecFixture(nil)
    end
    -- Temas aguardando revisão: geometria sem print. Sem nenhuma abertura no tema aprovado, não há o que medir.
    if not openedOnce then
        run.writer.Skip({ scene = scene.id, check = "theme_geometry", detail = "livro não abriu; temas aguardando revisão sem medida" })
        return
    end
    local sizes, lastSize = addon.SelfTest.TEXT_SIZES, nil
    for index, key in ipairs(addon.SelfTest.THEMES_PENDING) do
        local size, chapter = sizes[(index - 1) % #sizes + 1], BOOK_CHAPTERS[(index - 1) % #BOOK_CHAPTERS + 1]
        local theme = useTheme(key)
        deps.Settings.Set("textSize", size); deps.Settings.Set("themeAuto", false); deps.Settings.Set("theme", theme)
        local opened = isOpen() or (UI.Open() and waitFor(isOpen, 3))
        if not opened then
            result({ scene = scene.id, textSize = size, check = "opened", passed = false }); break
        end
        UI.Select(chapter); wait(API.SETTLE * 3)
        checkTheme(scene.id .. "_" .. chapter, size, frameCheck(size, theme))
        measure(scene.id .. "_" .. chapter, size, UI.Surface(), nil, nil, bookWindow())
        lastSize = size
    end
    if lastSize then close(lastSize) end
end

-- Modo de edição: contornos dentro da tela, grade, arrasto com encaixe e par, limite da área, dois cliques e Esc.
-- O arrasto percorre o mesmo caminho do mouse real (OnMouseDown, OnUpdate, OnMouseUp, OnDoubleClick e OnKeyDown
-- dos frames do NerdWow) com posições sintéticas da fonte injetável EditMode.SetCursorSource. O mouse e o teclado
-- do sistema não são movidos nem simulados; nada protegido é tocado.
local function editScene(scene)
    local deps, E = run.deps, addon.EditMode
    if not deps.Profiles then
        result({ scene = scene.id, check = "opened", passed = false, detail = "perfis indisponíveis" }); return
    end
    local function record(size, check, passed, detail)
        result({ scene = scene.id, textSize = size, check = check, passed = passed == true, detail = not passed and detail or nil })
    end
    for sizeIndex, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme = useTheme()
        deps.Settings.Set("textSize", size); deps.Settings.Set("themeAuto", false); deps.Settings.Set("theme", theme)
        deps.Settings.Set("gridSnap", true); deps.Settings.Set("pairMove", true)
        deps.Profiles.SetPieces({})
        local opened = E.Open(true) and waitFor(function() local s = E.Surface(); return s and s.shown end, 3)
        result({ scene = scene.id, textSize = size, check = "opened", passed = opened == true })
        if opened then
            wait(API.SETTLE)
            local screen = rectOf(UIParent) or { left = 0, bottom = 0, width = 0, height = 0 }
            local outside, count = {}, 0
            local labels,conflicts={},{}
            for id, ghost in pairs(E.Surface().ghosts) do
                local label=rectOf(ghost.tag)
                if not label or call(ghost.tag,"IsVisible")~=true or label.left<0 or label.bottom<0
                    or label.left+label.width>screen.width+1 or label.bottom+label.height>screen.height+1
                    or call(ghost.name,"IsTruncated")==true then
                    conflicts[#conflicts+1]=id
                else
                    for other,box in pairs(labels) do
                        if addon.LayoutCheck.Intersect(label,box) then conflicts[#conflicts+1]=id.."/"..other end
                    end
                    labels[id]=label
                end
                count = count + 1
                local rect = rectOf(ghost)
                if not rect or rect.left < -1 or rect.bottom < -1 or rect.left + rect.width > screen.width + 1
                    or rect.bottom + rect.height > screen.height + 1 then outside[#outside + 1] = id end
            end
            local bars=addon.ActionBarsUI and addon.ActionBarsUI.Surface()
            if bars and call(bars.root,"IsVisible") and not labels.actionBars then conflicts[#conflicts+1]="Bloco central" end
            for id,ui in pairs({playerFrame=addon.PlayerFrameUI,targetFrame=addon.TargetFrameUI}) do
                local own=ui.Surface()
                if own and call(own.root,"IsVisible") and not labels[id] then conflicts[#conflicts+1]=id end
            end
            record(size,"edit_labels",count>0 and #conflicts==0,table.concat(conflicts,", "))
            result({ scene = scene.id, textSize = size, check = "edit_outlines", passed = count > 0 and #outside == 0,
                detail = count == 0 and "nenhum contorno" or table.concat(outside, ", ") })
            -- Grade de 2u desde o canto superior esquerdo, mais o eixo central.
            local u = math.min(screen.width / 100, screen.height * 1.7778 / 100)
            local expected = math.ceil(screen.width / (2 * u) - 1e-6) + math.ceil(screen.height / (2 * u) - 1e-6) + 1
            local lines = 0
            for _, line in ipairs(E.Surface().grid or {}) do if call(line, "IsShown") == true then lines = lines + 1 end end
            record(size, "edit_grid", lines == expected, string.format("%d fios, esperado %d", lines, expected))
            shot(scene.id, size, nil)

            local root = E.Surface().root
            local scale = call(UIParent, "GetEffectiveScale") or 1
            local pointer = { x = 0, y = 0 }
            E.SetCursorSource(function() return pointer.x * scale, pointer.y * scale end)
            local function ghost() return E.Surface().ghosts.quest end
            local function handler(frame, name) return frame and frame.GetScript and frame:GetScript(name) end
            -- Aperta no centro do contorno, move em passos (cada passo é um quadro do OnUpdate) e solta.
            local function drag(dx, dy, keepPressed)
                local frame = ghost(); local rect = frame and rectOf(frame)
                local down, up = handler(frame, "OnMouseDown"), handler(frame, "OnMouseUp")
                if not rect or not down or not up then return false end
                pointer.x, pointer.y = rect.left + rect.width / 2, rect.bottom + rect.height / 2
                down(frame, "LeftButton")
                local update = handler(root, "OnUpdate")
                if not update then return false end
                for step = 1, 4 do
                    pointer.x = rect.left + rect.width / 2 + dx * step / 4
                    pointer.y = rect.bottom + rect.height / 2 + dy * step / 4
                    update(root, .016)
                end
                if not keepPressed then up(frame, "LeftButton") end
                return true
            end
            local function doubleClick()
                local frame = ghost(); local click = handler(frame, "OnDoubleClick")
                if click then click(frame, "LeftButton") end
            end
            local unit = screen.height / 100
            local stepSize = .5 * u / unit
            local wanted = math.floor(-37.3 / unit / stepSize + .5) * stepSize

            -- Encaixe de 0,5u e Mover em par ligado: a peça e a parceira andam juntas.
            local dragged = drag(-37.3, 0)
            local pieces = deps.Profiles.Pieces()
            local x = pieces.quest and pieces.quest.x
            record(size, "edit_drag_snap", dragged and x ~= nil and math.abs(x - wanted) < 1e-6,
                string.format("x %s, esperado %.4f", tostring(x), wanted))
            record(size, "edit_pair", pieces.merchant ~= nil and x ~= nil and math.abs((pieces.merchant.x or 0) - x) < 1e-6,
                "a parceira não acompanhou")
            -- Dois cliques devolvem as duas peças ao lugar padrão.
            doubleClick()
            pieces = deps.Profiles.Pieces()
            record(size, "edit_restore", pieces.quest == nil and pieces.merchant == nil, "dois cliques não restauraram")
            -- Mover em par desligado: só a peça arrastada muda.
            deps.Settings.Set("pairMove", false); wait(API.SETTLE)
            drag(-37.3, 0)
            pieces = deps.Profiles.Pieces()
            record(size, "edit_pair_off", pieces.quest ~= nil and pieces.merchant == nil, "a parceira mudou com o par desligado")
            doubleClick()
            -- Arrasto muito além do limite: durante o arrasto o contorno fica na área do pergaminho e na tela.
            drag(-99999, 99999, true)
            local rect = ghost() and rectOf(ghost())
            local area = addon.QuestPresentation.PaperArea(screen.width, screen.height)
            local inside = rect and rect.left >= area.left - 1 and screen.height - (rect.bottom + rect.height) >= area.top - 1
                and rect.left + rect.width <= screen.width + 1 and rect.bottom >= -1
            record(size, "edit_drag_limit", inside, "contorno fora da área")
            local up = handler(ghost(), "OnMouseUp"); if up then up(ghost(), "LeftButton") end
            local moved = deps.Profiles.Pieces().quest ~= nil
            doubleClick()
            record(size, "edit_drag_saved", moved and deps.Profiles.Pieces().quest == nil, "soltar não gravou ou dois cliques não restauraram")
            -- Esc durante um arrasto: sai do modo de edição gravando o que já foi arrastado.
            drag(-37.3, 0, true)
            local key = handler(root, "OnKeyDown")
            if key then key(root, "ESCAPE") end
            local keyUp = handler(root, "OnKeyUp"); if keyUp then keyUp(root, "ESCAPE") end
            record(size, "edit_escape", E.IsOpen() == false and deps.Profiles.Pieces().quest ~= nil, "Esc não fechou ou não gravou o arrasto")
            E.SetCursorSource(nil)
            deps.Profiles.SetPieces({})
        end
        E.Close()
        local closed = waitFor(function() local s = E.Surface(); return not (s and s.shown) end, 3)
        result({ scene = scene.id, textSize = size, check = "closed_restored", passed = closed })
    end
end

-- Cantos, menu do jogo, menu de contexto, olho do Localizador e janela Sobre (Integration/Corners.lua). Nenhum botão
-- seguro é clicado: o autoteste não abre janelas da Blizzard (o sentinela observa as aberturas reais). O teclado vai
-- pelo mesmo OnKeyDown do frame de teclas do NerdWow, como no modo de edição; o teclado do sistema não é tocado.
local function cornersScene(scene)
    local deps, C = run.deps, addon.CornersUI
    local function record(id, size, check, passed, detail)
        result({ scene = id, textSize = size, check = check, passed = passed == true, detail = not passed and detail or nil })
    end
    -- ADR-020: menu, menu de contexto e Sobre abrem junto do botão que os abriu, alinhados à borda dele, com qualquer
    -- posição do chat do jogo. Só a borda da tela muda o lugar.
    local function beside(id, size, frame, button, own)
        local s = C.Surface()
        local opener = s.buttons and s.buttons[button]
        local side = opener and opener.cornerSide
        local anchor = opener and rectOf(own and opener or s[side])
        local rect, screen = frame and rectOf(frame), rectOf(UIParent)
        if not anchor or not rect or not screen then record(id, size, "opens_beside", false, "botão ou janela sem retângulo"); return end
        local edge = side == "right" and anchor.left + anchor.width - rect.width or anchor.left
        local held = rect.left <= 24 or rect.left + rect.width >= screen.width - 24
        local gap = rect.bottom - anchor.bottom - anchor.height
        local below = anchor.bottom - rect.bottom - rect.height
        local near = gap >= -1 and gap <= 24 or below >= -1 and below <= 24
        record(id, size, "opens_beside", near and (math.abs(rect.left - edge) <= 1 or held),
            string.format("deslocada %.0f para o lado, vão de %.0f", rect.left - edge, gap))
    end
    if not C or not C.Surface or not C.Surface().left then
        run.writer.Skip({ scene = scene.id, check = "opened", detail = "cantos indisponíveis neste cliente" }); return
    end
    local enabled = deps.Settings.Read("cornersEnabled")
    deps.Settings.Set("cornersEnabled", true)
    for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme = useTheme()
        deps.Settings.Set("textSize", size); deps.Settings.Set("themeAuto", false); deps.Settings.Set("theme", theme)
        C.SetLfgForTest("queue"); wait(API.SETTLE)
        local s = C.Surface()
        checkTheme("cantos_esquerdo", size, s.theme)
        record("cantos_esquerdo", size, "corners_shown", call(s.left, "IsVisible") == true and call(s.right, "IsVisible") == true
            and s.eye and call(s.eye, "IsVisible") == true, "cantos ou olho escondidos")
        measure("cantos_esquerdo", size, s.left, nil); shot("cantos_esquerdo", size, s.left)
        C.SetLfgForTest(nil); wait(API.SETTLE)
        measure("cantos_direito", size, s.right, nil); shot("cantos_direito", size, s.right)
        -- Menu do jogo: abre, busca sem acento, setas e Esc com o foco de volta ao botão Menu.
        C.Query(""); C.OpenMenu(); wait(API.SETTLE)
        s = C.Surface()
        local opened = s.menu and call(s.menu, "IsVisible") == true
        record("menu_jogo", size, "opened", opened, "menu não abriu")
        if opened then
            C.SetMenuFixtureForTest(true)
            wait(API.SETTLE)
            local menuRect,screenRect=rectOf(s.menu),rectOf(UIParent)
            local rowCount=#(s.menu.order or {})
            local total=#addon.Corners.MICRO
            record("menu_jogo",size,"menu_complete",rowCount==total,
                string.format("%d de %d itens: %s",rowCount,total,table.concat(s.menu.order or {},",")))
            record("menu_jogo",size,"menu_bounds",menuRect and screenRect and menuRect.bottom>=-1
                and menuRect.bottom+menuRect.height<=screenRect.height+1,
                "altura "..tostring(menuRect and menuRect.height).." da tela "..tostring(screenRect and screenRect.height))
            measure("menu_jogo", size, s.menu, nil); beside("menu_jogo", size, s.menu, "menu"); shot("menu_jogo", size, s.menu)
            C.SetMenuFixtureForTest(nil)
            C.Query("colecoes")
            local order = table.concat(C.Surface().menu.order or {}, ",")
            record("menu_jogo", size, "menu_search", order == "mounts,collections", "busca devolveu " .. order)
            C.Query(""); C.Key("DOWN"); C.Key("DOWN")
            record("menu_jogo", size, "menu_keyboard", C.Surface().cursor == 2, "cursor " .. tostring(C.Surface().cursor))
            C.Key("ESCAPE"); wait(API.SETTLE)
            record("menu_jogo", size, "menu_focus_return", call(s.menu, "IsVisible") ~= true and C.Surface().focus == "menu",
                "foco em " .. tostring(C.Surface().focus))
            -- 0.25.0: "Menu do Addon Nerdistórias" logo abaixo de "Menu do Jogo" (Sistema), achado pela busca sem acento;
            -- Enter abre o livro de Configurações e, de novo, fecha; o foco volta ao botão Menu.
            local config = addon.ConfigurationUI
            local wasOpen = config.IsOpen()
            if wasOpen then config.Close() end
            C.OpenMenu(); wait(API.SETTLE)
            local full = C.Surface().menu.order or {}
            local rows = C.Surface().menuRows
            local gameBottom, bookTop = call(rows.menu, "GetBottom"), call(rows.addon, "GetTop")
            record("menu_jogo", size, "menu_addon_place", full[#full - 1] == "menu" and full[#full] == "addon"
                and type(gameBottom) == "number" and type(bookTop) == "number" and math.abs(gameBottom - bookTop) <= 1,
                "ordem " .. table.concat(full, ",") .. "; base do Menu do Jogo " .. tostring(gameBottom) .. ", topo do item " .. tostring(bookTop))
            -- 0.59.0: "nerdistorias" acha o Menu do Addon e também Sobre (a descrição cita a marca); os dois são
            -- resultados certos, em qualquer ordem, e nenhum outro. O teclado desce até a linha do Menu do Addon
            -- pela posição dela. 0.59.1: a contagem parte do cursor atual (a busca já marca o primeiro resultado);
            -- na 0.59.0 descia "posição" vezes, dava a volta na lista e o Enter abria o Sobre.
            local function pick(id)
                local order = C.Surface().menu.order or {}
                for index, value in ipairs(order) do
                    if value == id then
                        for _ = 1, (index - (C.Surface().cursor or 0)) % #order do C.Key("DOWN") end
                        return C.Surface().cursor == index
                    end
                end
                return false
            end
            C.Query("nerdistorias")
            local order = C.Surface().menu.order or {}
            local found = table.concat(order, ",")
            local valid = { about = true, addon = true }
            local hits, extra = {}, 0
            for _, id in ipairs(order) do if valid[id] then hits[id] = true else extra = extra + 1 end end
            record("menu_jogo", size, "menu_addon_search", hits.addon == true and hits.about == true and extra == 0,
                "busca devolveu " .. found .. " (esperado: about e addon)")
            local marked = pick("addon"); C.Key("ENTER"); wait(API.SETTLE)
            -- 0.59.1: o livro fica com o foco (o contorno não volta ao botão Menu), como Sobre e as outras janelas.
            -- 0.59.2: nenhum canto com foco, nem o que sobrou do Esc da cena anterior (UI.HandOff).
            record("menu_jogo", size, "menu_addon_open", marked and config.IsOpen() == true and call(s.menu, "IsVisible") ~= true
                and C.Surface().focus == nil, "linha marcada " .. tostring(marked) .. ", livro " .. tostring(config.IsOpen())
                .. ", foco em " .. tostring(C.Surface().focus))
            C.OpenMenu(); wait(API.SETTLE); C.Query("addon"); pick("addon"); C.Key("ENTER"); wait(API.SETTLE)
            record("menu_jogo", size, "menu_addon_close", config.IsOpen() ~= true, "o livro continuou aberto")
            if wasOpen and not config.IsOpen() then config.Open() end
        end
        -- Menu de contexto da bolsa (clique direito).
        local context = C.Context("bags"); wait(API.SETTLE)
        s = C.Surface()
        record("menu_contexto", size, "opened", context and s.context and call(s.context, "IsVisible") == true, "menu de contexto não abriu")
        if context and s.context then
            measure("menu_contexto", size, s.context, nil); beside("menu_contexto", size, s.context, "bags", true); shot("menu_contexto", size, s.context)
            C.Key("ESCAPE"); wait(API.SETTLE)
            record("menu_contexto", size, "menu_focus_return", C.Surface().focus == "bags", "foco em " .. tostring(C.Surface().focus))
        end
        -- Sobre: versão do TOC, endereço selecionado para Ctrl+C e aviso de fã.
        -- 0.57.0: o rodapé de desempenho usa valores fictícios fixos (o print não muda a cada execução); a leitura real
        -- das APIs do jogo é conferida à parte, sem ir para a tela. Devolvido abaixo e em cleanup.
        local statsOK, statsFault = true, nil
        if C.ReadAboutStats then statsOK, statsFault = pcall(C.ReadAboutStats) end
        record("sobre", size, "about_stats_api", statsOK, "leitura das APIs do jogo: " .. tostring(statsFault))
        if C.UseAboutStatsSource then C.UseAboutStatsSource(function() return { home = 32, world = 45, cpu = .08, memory = 3276.8 } end) end
        C.ToggleAbout(true); waitFor(function() local a = C.Surface().about; return a and call(a, "IsVisible") == true end, 3)
        s = C.Surface()
        local about = s.about and call(s.about, "IsVisible") == true
        record("sobre", size, "opened", about, "Sobre não abriu")
        if about then
            record("sobre", size, "about_url", s.url and s.url:GetText() == C.ABOUT.site, "endereço ausente")
            local frame = s.aboutWindow and s.aboutWindow.Parts().frame
            -- 0.24.0: a arte (QR e avatar) carrega de forma assíncrona; o print espera IsObjectLoaded até API.ART_WAIT.
            local missing = {}
            local loaded = waitFor(function()
                missing = {}
                for key, tex in pairs(s.aboutArt or {}) do
                    if type(tex.IsObjectLoaded) == "function" and not tex:IsObjectLoaded() then missing[#missing + 1] = key end
                end
                return #missing == 0
            end, API.ART_WAIT)
            table.sort(missing)
            record("sobre", size, "art_loaded", loaded, "arte não carregou em " .. API.ART_WAIT .. " s: " .. table.concat(missing, ", "))
            local cols = s.aboutColumns
            record("sobre", size, "columns_aligned", cols and math.abs(cols[1] - cols[2]) < 1 or false,
                "colunas terminam em alturas diferentes")
            local stats = C.AboutStatsState and C.AboutStatsState()
            record("sobre", size, "about_stats", stats ~= nil and stats.ticking and stats.reads >= 1
                and stats.texts.latency == "casa 32 ms · mundo 45 ms" and stats.texts.cpu == "0,08 ms por quadro"
                and stats.texts.memory == "3,2 MB",
                stats and string.format("%s | %s | %s (%d leituras)", tostring(stats.texts.latency), tostring(stats.texts.cpu),
                    tostring(stats.texts.memory), stats.reads) or "rodapé de desempenho ausente")
            local window = s.aboutWindow.Parts()
            measure("sobre", size, frame, nil, nil, window); beside("sobre", size, frame, "about"); shot("sobre", size, frame)
            frostShots("sobre", size, frame, frame, window)
        end
        C.ToggleAbout(false); wait(API.SETTLE)
        -- Fechada: nenhuma leitura nova depois de um intervalo inteiro.
        if C.AboutStatsState then
            local closed = C.AboutStatsState()
            wait(C.ABOUT_STATS.interval + API.SETTLE)
            local after = C.AboutStatsState()
            record("sobre", size, "about_stats_closed", not after.ticking and after.reads == closed.reads,
                string.format("%d leituras com a janela fechada", after.reads - closed.reads))
        end
        if C.UseAboutStatsSource then C.UseAboutStatsSource(nil) end
    end
    deps.Settings.Set("cornersEnabled", enabled ~= false)
end

-- Notificações (0.24.0, Integration/Notifications.lua): amostras de todos os tipos com nomes fictícios (nada é gravado;
-- o sentinela fica parado durante o autoteste). Pilha cheia com "+N", "×N", cartão aberto e linhas recolhidas; histórico
-- do sino; modo discreto. Mede a pilha contra o minimapa, o rastreador de objetivos, os cantos e as janelas abertas.
local NOTIFY_SAMPLES = { "rep", "level", "order", "invite", "ach", "explore", "done", "quest", "talk", "loot", "loot", "whisper" }
-- O rastreador fictício ocupa 9,6u à direita e não pode deslocar a pilha.
local NOTIFY_TRACKER_INSET = 9.6
local function notificationsScene(scene)
    local deps, Nn = run.deps, addon.NotificationsUI
    local function record(id, size, check, passed, detail)
        result({ scene = id, textSize = size, check = check, passed = passed == true, detail = not passed and detail or nil })
    end
    if not Nn or not Nn.Surface or not Nn.Surface().root then
        run.writer.Skip({ scene = scene.id, check = "opened", detail = "notificações indisponíveis neste cliente" }); return
    end
    local options = { ntfEnabled=true, ntfMax=4, ntfDuration=15, ntfCombat=false, ntfSound=false, ntfTypewriter=true }
    for _,kind in ipairs(NOTIFY_SAMPLES) do
        local key=addon.Notifications.TYPES[kind].option
        if key then options[key]=true end
    end
    local saved = {}
    for key in pairs(options) do saved[key] = deps.Settings.Read(key) end
    deps.Settings.Apply(options)
    Nn.UseFixtureForTest(true)
    local screen = assert(rectOf(UIParent), "sem área para a cena de notificações")
    local inset = math.min(screen.width,screen.height*3440/1440)/100*NOTIFY_TRACKER_INSET
    local tracker = {left=screen.width-inset,top=0,width=inset,height=screen.height,name="rastreador fictício"}
    local function cross(a, b)
        return a and b and a.left < b.left + b.width - .5 and b.left < a.left + a.width - .5 and a.bottom < b.bottom + b.height - .5
            and b.bottom < a.bottom + a.height - .5
    end
    local function placeChecks(id, size, s)
        local stack = rectOf(s.root)
        local expected=addon.Pieces.Place("notifications",screen.width,screen.height,nil,
            deps.Profiles and deps.Profiles.Pieces(),{scale=deps.Settings.Read("interfaceScale"),alpha=deps.Settings.Read("pieceAlpha")})
        record(id,size,"notifications_position",stack and expected
            and math.abs(stack.left+stack.width-expected.left-expected.width)<=1
            and math.abs(screen.height-stack.bottom-stack.height-expected.top)<=1,
            "topo ou borda direita diverge do Modo de edição")
        if s.moved then return end
        -- 0.26.0: com o minimapa do NerdWow, a base é a da peça inteira (faixa, disco e relógio).
        local own = addon.MinimapFrameUI and addon.MinimapFrameUI.Surface and addon.MinimapFrameUI.Surface().root
        local minimap = call(own, "IsVisible") == true and rectOf(own) or call(rawget(_G, "Minimap"), "IsVisible") == true and rectOf(Minimap) or nil
        if minimap then
            record(id, size, "notify_below_minimap", stack and stack.bottom + stack.height <= minimap.bottom + 1, "pilha acima da base do minimapa")
            record(id, size, "notify_right_edge", stack and stack.left + stack.width <= minimap.left + minimap.width + 1, "pilha passa da borda direita do minimapa")
        end
        local hits = {}
        for _, name in ipairs({ "NerdWowCornerLeft", "NerdWowCornerRight" }) do
            local frame = rawget(_G, name)
            if call(frame, "IsVisible") == true and cross(stack, rectOf(frame)) then hits[#hits + 1] = name end
        end
        record(id, size, "notify_clear", #hits == 0, "cobre " .. table.concat(hits, ", "))
    end
    for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme = useTheme()
        deps.Settings.Set("textSize", size); deps.Settings.Set("themeAuto", false); deps.Settings.Set("theme", theme)
        Nn.SetObstaclesForTest({tracker}, true); Nn.Reset(); Nn.Layout()
        for _, kind in ipairs(NOTIFY_SAMPLES) do Nn.Sample(kind) end
        -- Entrada, posição e fala letra a letra assentadas antes de medir.
        wait(API.SETTLE * 6)
        local s = Nn.Surface()
        checkTheme("notificacoes", size, s.theme)
        local shown = call(s.root, "IsVisible") == true
        record("notificacoes", size, "opened", shown, "pilha escondida")
        if shown then
            local cards = s.cards
            record("notificacoes", size, "notify_full", #cards == 4, #cards .. " cartões em vez de 4")
            record("notificacoes", size, "notify_overflow", s.model.over > 0 and call(s.more, "IsVisible") == true, "sem \"+N no histórico\"")
            local merged
            for _, item in ipairs(s.model.history) do if item.type == "loot" and item.count > 1 then merged = true end end
            record("notificacoes", size, "notify_merge", merged == true, "saque repetido sem ×N")
            record("notificacoes", size, "notify_open_collapsed", cards[1] and cards[1].open == true and cards[2] and cards[2].open == false,
                "o mais novo não está aberto ou o anterior não recolheu")
            local quest,corner=addon.QuestWindow,addon.CornersUI
            if quest and corner and global("C_QuestLog") then
                quest.UseFixture(addon.SelfTestFixtures.AccountQuests())
                quest.Toggle(true)
                corner.ToggleAbout(true)
                wait(API.SETTLE)
                local function above(window)
                    local layer=STRATA[call(window,"GetFrameStrata")]
                    return call(window,"IsVisible")==true and layer and layer<STRATA.TOOLTIP
                end
                record("notificacoes",size,"notifications_top",
                    call(s.root,"IsVisible")==true and call(s.root,"GetFrameStrata")=="TOOLTIP"
                    and above(quest.Surface().frame) and above(corner.Surface().about),
                    "confira a pilha sobre Missões e Sobre")
                corner.ToggleAbout(false)
                quest.Toggle(false)
                quest.UseFixture(nil)
                wait(API.SETTLE)
            end
            placeChecks("notificacoes", size, s)
            measure("notificacoes", size, s.root, nil); shot("notificacoes", size, s.root)
            -- Histórico do sino.
            Nn.ToggleHistory(true); wait(API.SETTLE)
            s = Nn.Surface()
            local rows = 0
            for _, row in ipairs(s.rows) do if call(row, "IsVisible") == true then rows = rows + 1 end end
            record("notificacoes_historico", size, "opened", s.historyOpen and call(s.history, "IsVisible") == true and rows > 0, "histórico vazio ou fechado")
            local fit=s.historyFit
            if fit and s.rect and fit.textWidth then
                local px=addon.FontAPI.PixelsPerUnit(s.history) or 1
                local kinds={}
                for _,notice in ipairs(s.model.history) do kinds[#kinds+1]=notice.type end
                run.writer.NotificationEvidence(string.format(
                    "%d%%: %s · %d linhas · x %.1f px · lista %.1f px · texto %.1f px · passo %.2f px · altura útil %.1f px · fim da 7ª %.1f px",
                    size,table.concat(kinds,","),fit.rows,s.rect.left*px/s.rect.scale,fit.listWidth*px,fit.textWidth*px,
                    fit.pitch*px,fit.height*px,(fit.seventhBottom or 0)*px))
            end
            measure("notificacoes_historico", size, s.root, nil); shot("notificacoes_historico", size, s.root)
            Nn.ToggleHistory(false)
            -- Modo discreto: uma área ocupada da largura da tela; a pilha some, o sino fica e conta.
            Nn.SetObstaclesForTest({ { left = 0, top = 0, width = screen.width, height = screen.height, name = "teste" } }, true)
            Nn.Layout(); local quiet = Nn.Sample("level"); wait(API.SETTLE)
            s = Nn.Surface()
            record("notificacoes_discreto", size, "notify_quiet", s.quiet == true and quiet == "quiet" and call(s.bell, "IsVisible") == true
                and s.model.Badge() > 0 and call(s.more,"IsVisible")~=true, "modo discreto não ficou só com o sino ou não guardou a contagem")
            shot("notificacoes_discreto", size, s.root)
        end
    end
    Nn.SetObstaclesForTest(nil); Nn.UseFixtureForTest(false)
    deps.Settings.Apply(saved); Nn.Layout()
end

-- 0.26.0: minimapa redesenhado (Integration/MinimapFrame.lua). Correio e coordenadas por dados fictícios de teste
-- (nenhum remetente real); zoom e opções do jogador devolvidos no fim. O sinal é só o nativo do Minimap (0.26.2). Nenhum
-- botão seguro é clicado (o mapa, o calendário e o relógio da Blizzard não abrem no autoteste).
local function minimapScene(scene)
    local deps, Mm = run.deps, addon.MinimapFrameUI
    local function record(id, size, check, passed, detail)
        result({ scene = id, textSize = size, check = check, passed = passed == true, detail = not passed and detail or nil })
    end
    if not Mm or not Mm.Surface or not Mm.Surface().root then
        run.writer.Skip({ scene = scene.id, check = "opened", detail = "minimapa indisponível neste cliente" }); return
    end
    local keys = { "minimapEnabled", "minimapZone", "minimapTracking", "minimapCalendar", "minimapZoomButtons", "minimapMail",
        "minimapClock", "minimapCoords" }
    local saved = {}
    for _, key in ipairs(keys) do saved[key] = deps.Settings.Read(key); deps.Settings.Set(key, true) end
    local level = Mm.ZoomState()
    local function cross(a, b)
        return a and b and a.left < b.left + b.width - .5 and b.left < a.left + a.width - .5 and a.bottom < b.bottom + b.height - .5
            and b.bottom < a.bottom + a.height - .5
    end
    for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme = useTheme()
        deps.Settings.Set("textSize", size); deps.Settings.Set("themeAuto", false); deps.Settings.Set("theme", theme)
        Mm.SetMailForTest({ "Correio de exemplo" }); Mm.SetCoordsForTest({ x = .5281, y = .4302 })
        Mm.Apply(); wait(API.SETTLE)
        local s = Mm.Surface()
        checkTheme("minimapa", size, s.theme)
        local opened = call(s.root, "IsVisible") == true and s.adopted == true
        record("minimapa", size, "opened", opened, "minimapa escondido ou sem o Minimap da Blizzard")
        if opened then
            record("minimapa", size, "minimap_head", call(s.head, "IsVisible") == true and call(s.zone, "IsVisible") == true
                and call(s.tracking, "IsVisible") == true and call(s.calendar, "IsVisible") == true and (call(s.zone.label, "GetText") or "") ~= "",
                "faixa incompleta (rastreamento, nome do local ou calendário)")
            record("minimapa", size, "minimap_rim", call(s.rim, "IsVisible") == true and call(Minimap, "GetParent") == s.holder, "aro ausente ou mapa fora do disco")
            -- 0.26.1: terreno visível (a 0.26.0 deixou o disco preto). Um addon não lê a cor dos pixels; mede as condições
            -- em que o jogo desenha o terreno: Minimap visível e opaco, estrato e nível nativos, terreno ligado (ou o
            -- HybridMinimap com o mapa dele) e a camada refeita na escala atual.
            local terrain, why = Mm.Terrain()
            record("minimapa", size, "minimap_terrain", terrain, "disco sem terreno: " .. table.concat(why or {}, "; "))
            record("minimapa", size, "minimap_mail", call(s.mail, "IsVisible") == true, "aviso de correio escondido")
            local text = Mm.CoordsText()
            record("minimapa", size, "minimap_coords", text ~= "" and text ~= "—", "coordenadas fora de instância: " .. tostring(text))
            record("minimapa", size, "minimap_clock", (call(s.clock.label, "GetText") or "") ~= "", "relógio vazio")
            -- Nativos trocados: Hide e entrada desligada; o suporte do Modo de edição fica inerte.
            local native = true
            for frame, entry in pairs(s.hidden) do
                if not entry.wrapper and call(frame, "IsVisible") == true then native = false end
                if call(frame, "IsMouseEnabled") == true or call(frame, "IsMouseWheelEnabled") == true then native = false end
            end
            record("minimapa", size, "minimap_natives", native, "botão nativo trocado ainda visível ou clicável")
            -- Rastreador e faixa de bônus da Blizzard nunca cobertos.
            local box = rectOf(s.root)
            local hits = {}
            for _, name in ipairs({ "ObjectiveTrackerFrame", "UIWidgetBelowMinimapContainerFrame" }) do
                local frame = rawget(_G, name)
                if call(frame, "IsVisible") == true and cross(box, rectOf(frame)) then hits[#hits + 1] = name end
            end
            record("minimapa", size, "minimap_clear", #hits == 0, "cobre " .. table.concat(hits, ", "))
            measure("minimapa", size, s.root, nil)
            local originalAlpha=call(s.holder,"GetAlpha")
            Mm.SetShotFixture(true); wait(API.SETTLE)
            local caption=call(s.zone.label,"GetText") or ""
            local prefix=caption:match("^(.+)…$")
            local fits=caption=="Distrito dos Anões" or prefix and ("Distrito dos Anões"):sub(1,#prefix)==prefix
            record("minimapa",size,"minimap_fixture",call(s.holder,"GetAlpha")==0
                and call(s.disc.fixture,"IsShown")==true and fits and (call(s.zone.label,"GetUnboundedStringWidth") or math.huge)<=(call(s.zone.label,"GetWidth") or 0)+.5
                and call(s.clock.label,"GetText")=="12:34","disco, zona ou relógio fictício ausente")
            shot("minimapa", size, s.root)
            Mm.SetShotFixture(false)
            record("minimapa",size,"minimap_fixture_restored",call(s.holder,"GetAlpha")==originalAlpha
                and call(s.disc.fixture,"IsShown")==false,"suporte ou disco fictício não voltou ao estado original")
        end
        Mm.SetMailForTest(nil)
    end
    -- Zoom em mais de um nível (os do jogo) e de volta ao do jogador.
    local _, levels = Mm.ZoomState()
    local up = Mm.Zoom(1); local up2 = Mm.Zoom(1)
    record("minimapa", nil, "minimap_zoom", levels > 2 and up2 ~= level and up2 >= up, "zoom não mudou: de " .. tostring(level) .. " para " .. tostring(up2))
    for _ = 1, 12 do
        local now = Mm.ZoomState()
        if now == level then break end
        Mm.Zoom(now > level and -1 or 1)
    end
    -- Coordenadas em instância (o jogo não informa a posição): traço, sem erro.
    Mm.SetCoordsForTest(false); Mm.Refresh()
    record("minimapa", nil, "minimap_coords_instance", Mm.CoordsText() == "—", "instância sem o traço: " .. tostring(Mm.CoordsText()))
    Mm.SetCoordsForTest(nil)
    for _, key in ipairs(keys) do if saved[key] ~= nil then deps.Settings.Set(key, saved[key]) end end
    Mm.Apply()
end

-- 0.59.0: abas Histórias e Conta da janela Missões, com os dados fictícios na composição do mockup (O Império de
-- Zul'Drak escolhida; Lunaris, Thalyss, Seraphine, Kaelthar, Mirabel e Brontus na tabela). Além do print e das
-- verificações de toda cena (texto, clique, contraste, regiões), confere os ícones do exemplo, o redesenho parado,
-- o cabeçalho fixo da tabela ao rolar e que "sem registro" e "não iniciada" são estados diferentes.
-- (fixtureIcons: declarado antes de viewScene, que também o usa na cena vendedor.)
local function storyScenes(UI,fixture,size,visible,accountRegions)
    local H=addon.QuestStories
    local icons={}
    for _,story in ipairs(fixture.stories.stories) do icons[#icons+1]=story end
    for _,char in ipairs(fixture.stories.chars) do icons[#icons+1]=char end
    for i,scene in ipairs({"missoes_historias","missoes_conta"}) do
        UI.SetTab(i+1)
        UI.Query("")
        wait(API.SETTLE)
        local s=UI.Surface()
        local ok=visible and s.tab==i+1
        if i==1 then
            ok=ok and #s.rows==#fixture.stories.stories and s.storyKey=="a36"
            result({scene=scene,textSize=size,check="story_selected",passed=ok==true,
                detail=string.format("aba %s, %d histórias, escolhida %s",tostring(s.tab),#(s.rows or {}),tostring(s.storyKey))})
        else
            local before
            for _,b in ipairs(s.controls or {}) do
                if b:IsShown() and b.personHeader and b.fullName=="Lunaris" then before=b:GetTop() end
            end
            -- 0.59.1 (regra de legibilidade): nenhum nome de coluna cortado. O texto do rótulo é o nome inteiro e a
            -- largura natural dele cabe na largura do rótulo; a dica tem nome, reino e classe.
            local heads,cut,tipOk,worst=0,0,true,nil
            for _,b in ipairs(s.controls or {}) do
                if b:IsShown() and b.personHeader then
                    heads=heads+1
                    local label=b.label
                    local natural=call(label,"GetUnboundedStringWidth") or 0
                    local room=call(label,"GetWidth") or 0
                    if call(label,"GetText")~=b.fullName or natural>room+.5 then
                        cut=cut+1; worst=worst or string.format("%s (%.1f de %.1f)",tostring(b.fullName),natural,room)
                    end
                    local tip=b.description or ""
                    if tip:sub(1,#b.fullName+4)~=b.fullName.." · " or not tip:find("\n.+ · %d+ de") then tipOk=false end
                end
            end
            result({scene=scene,textSize=size,check="account_names_whole",passed=heads>0 and cut==0,
                detail=string.format("%d colunas; %d nomes cortados%s; páginas de personagens %s",heads,cut,
                    worst and " (primeiro: "..worst..")" or "",tostring(s.colPages))})
            result({scene=scene,textSize=size,check="account_name_tooltip",passed=heads>0 and tipOk,
                detail="dica com nome, reino e classe"})
            UI.Scroll(3); wait(API.SETTLE)
            local after
            local moved=UI.Surface().offset
            for _,b in ipairs(UI.Surface().controls or {}) do
                if b:IsShown() and b.personHeader and b.fullName=="Lunaris" then after=b:GetTop() end
            end
            UI.Scroll(-1000); wait(API.SETTLE)
            result({scene=scene,textSize=size,check="account_header_fixed",
                passed=before~=nil and after~=nil and moved==3 and math.abs(before-after)<.5,
                detail="cabeçalho antes "..tostring(before)..", depois "..tostring(after)..", deslocamento "..tostring(moved)})
            -- Personagem que não entrou depois desta versão: "sem registro", nunca "não iniciada".
            local model=H.Model(addon.SelfTestFixtures.AccountStories(fixture,{Brontus=true}))
            local brontus,mirabel
            for _,c in ipairs(model.chars) do if c.name=="Brontus" then brontus=c elseif c.name=="Mirabel" then mirabel=c end end
            local unknown=brontus and H.Cell(brontus,12546)
            local none=mirabel and H.Cell(mirabel,12546)
            local legend=false
            for _,b in ipairs(UI.Surface().controls or {}) do
                if b:IsShown() and b.description=="Brontus: "..H.NOT_STARTED then legend=true end
            end
            result({scene=scene,textSize=size,check="account_unregistered",
                passed=unknown=="unknown" and none=="none" and H.UNREGISTERED~=H.NOT_STARTED and legend,
                detail="sem registro "..tostring(unknown)..", não iniciada "..tostring(none)..", casa de Brontus "..tostring(legend)})
            s=UI.Surface()
            ok=ok and #s.rows>0
        end
        if i==1 then fixtureIcons(icons,scene) end
        if ok then
            accountRegions(scene,size,s)
            checkTheme(scene,size,s.theme)
            measure(scene,size,s.root,nil,nil,s.window)
            local before=UI.Surface().renders
            wait(API.SETTLE*2)
            result({scene=scene,textSize=size,check="idle_redraw",passed=type(before)=="number" and UI.Surface().renders==before,
                detail=tostring(UI.Surface().renders-(before or 0)).." redesenhos parada"})
            shot(scene,size,s.frame)
        end
    end
    UI.SetTab(1)
end

local function accountScene(collections,quests)
    if quests and not (global("C_QuestLog") and global("C_QuestLog").GetNumQuestLogEntries) then return end
    local id=quests and "quests" or collections and 'collections' or 'economy'
    local row=quests and "qlog" or collections and 'mounts' or 'economy'
    local UI = quests and addon.QuestWindow or collections and addon.CollectionsUI or addon.EconomyUI
    if collections and not global("C_MountJournal") then return end
    if not UI or not global("C_CurrencyInfo") then
        run.writer.Skip({ scene = "economia", check = "window", detail = "API de Moedas indisponível" })
        return
    end
    local settings = run.deps.Settings
    local C = addon.CornersUI
    local saved = { cornersEnabled = settings.Read("cornersEnabled") }
    local temporary = { cornersEnabled = true }
    local field = addon.Corners.Field("right", addon.Corners.SLOTS)
    saved[field] = settings.Read(field)
    temporary[field] = id
    -- A configuração de teste é temporária. O perfil pode ocultar cantos ou retirar o botão.
    for _, corner in ipairs({"left","right"}) do
        for slot = 1, addon.Corners.SLOTS do
            local key = addon.Corners.Field(corner, slot)
            if key ~= field and settings.Read(key) == id then
                temporary[key], saved[key] = "none", id
            end
        end
    end
    settings.Apply(temporary)
    local profiles = run.deps.Profiles
    local pieces = profiles and profiles.Pieces()
    if pieces then
        local shown = profiles.Pieces()
        shown.cornerRight = shown.cornerRight or {}
        shown.cornerRight.shown = true
        profiles.SetPieces(shown)
    end
    local fixture=quests and addon.SelfTestFixtures.AccountQuests() or collections and addon.SelfTestFixtures.AccountCollections() or addon.SelfTestFixtures.Economy()
    UI.UseFixture(fixture)
    local function accountRegions(scene,size,surface)
        for _,region in ipairs(surface.regions or {}) do
            result({scene=scene,textSize=size,check="region_"..region.name,passed=region.visible==true})
        end
        result({scene=scene,textSize=size,check="regions_count",passed=surface.regions and #surface.regions==6})
    end
    run.economyOpened = UI
    local function click(button)
        if button and button:IsVisible() then button:Click("LeftButton") end
        local surface = UI.Surface()
        return surface.frame and surface.frame:IsVisible() == true
    end
    for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme = useTheme()
        settings.Apply({ textSize = size, themeAuto = false, theme = theme })
        UI.Toggle(false)
        wait(API.SETTLE)
        local visible = click(C.Surface().buttons[id])
        if collections and visible then UI.SetTab(1) end
        result({ scene = quests and "missoes_registro" or collections and "colecoes_montarias" or "economia_personagem", textSize = size, check = id.."_corner_open", passed = visible == true })
        UI.Toggle(false)
        C.OpenMenu()
        C.Query(quests and "missoes" or collections and "colecoes" or "economia")
        wait(API.SETTLE)
        visible = click(C.Surface().menuRows[row])
        result({ scene = quests and "missoes_registro" or collections and "colecoes_montarias" or "economia_conta", textSize = size, check = id.."_menu_open", passed = visible == true })
        C.CloseList(false)
        C.Query("")
        if quests then
            for i,scene in ipairs({"missoes_registro","missoes_busca"}) do
                UI.Query(i==2 and "prontas" or "")
                wait(API.SETTLE)
                local s=UI.Surface()
                local expected=i==2 and 0 or 5
                local ok=visible and s.rows and #s.rows==expected and (i==2 or s.rows[s.selected] and s.rows[s.selected].title=="Reivindicação")
                result({scene=scene,textSize=size,check="quest_filter",passed=ok==true})
                if ok then
                    accountRegions(scene,size,s)
                    checkTheme(scene,size,s.theme)
                    measure(scene,size,s.root,nil,nil,s.window)
                    shot(scene,size,s.frame)
                end
            end
            storyScenes(UI,fixture,size,visible,accountRegions)
        elseif collections then
            for i,scene in ipairs({"colecoes_montarias","colecoes_busca","colecoes_transmog","colecoes_conquistas"}) do
                if i>=3 then UI.SetTab(i-1) end
                UI.Query(i==2 and "fonte:chefe" or "")
                wait(API.SETTLE)
                local s=UI.Surface()
                local expected=i==4 and #fixture.ach or i==3 and #fixture.tmog or #fixture.rows
                if i==2 then
                    expected=0
                    for _,mount in ipairs(fixture.rows) do if mount.source=="chefe" then expected=expected+1 end end
                end
                local title=i==4 and "Uma horda de cascos" or i==3 and "Glaive de Guerra de Azzinoth" or "Cabeça de Mimiron"
                local ok=visible and s.rows and #s.rows==expected and (i<3 or s.tab==i-1) and s.rows[s.selected] and s.rows[s.selected].name==title
                result({scene=scene,textSize=size,check="mount_filter",passed=ok==true})
                if ok then
                    accountRegions(scene,size,s)
                    checkTheme(scene,size,s.theme)
                    measure(scene,size,s.root,nil,nil,s.window)
                    shot(scene,size,s.frame)
                end
            end
        else
            for tab, name in ipairs({ "economia_personagem", "economia_conta" }) do
                UI.SetTab(tab)
                local modes = tab == 2 and { name, "economia_moedas", "economia_reputacao" } or { name }
                for mode, scene in ipairs(modes) do
                    if tab == 2 then UI.SetMode(mode) end
                    wait(API.SETTLE)
                    local surface = UI.Surface()
                    local opened = surface.geometry and surface.tab == tab and surface.frame:IsVisible()
                    result({ scene = scene, textSize = size, check = "opened", passed = opened == true })
                    if opened then
                        checkTheme(scene, size, surface.theme)
                        if UI.Audit then
                            local regions,flow,graph,font,finish=UI.Audit()
                            for _,region in ipairs(regions) do
                                result({scene=scene,textSize=size,check="region_"..region.name,passed=region.visible})
                            end
                            result({scene=scene,textSize=size,check="economy_flow",passed=flow})
                            result({scene=scene,textSize=size,check="economy_font_scale",passed=font})
                            result({scene=scene,textSize=size,check="economy_cards_have_content",passed=finish.content})
                            result({scene=scene,textSize=size,check="economy_integer_item_level",passed=finish.itemLevel})
                            result({scene=scene,textSize=size,check="economy_class_contrast",passed=finish.contrast})
                            if tab==1 then result({scene=scene,textSize=size,check="economy_gold_dominant",passed=finish.gold}) end
                            if tab==1 then result({scene=scene,textSize=size,check="economy_chart_points",passed=graph}) end
                        end
                        measure(scene, size, surface.root, nil, nil, surface.window)
                        shot(scene, size, surface.frame)
                    end
                end
            end
        end
    end
    UI.Toggle(false)
    UI.UseFixture(nil)
    run.economyOpened = nil
    settings.Apply(saved)
    if pieces then profiles.SetPieces(pieces) end
end

-- 0.53.0: janela Bolsas e profissões (Integration/BagsWindow.lua), que substitui a bolsa do jogo e a janela Itens da
-- conta. Primeiro, com as bolsas reais e sem print: B e os atalhos abrem a aba Bolsas, as bolsas padrão ficam
-- escondidas, cada casa do personagem atual tem o seu botão seguro e abrir e fechar dentro e fora de combate (simulado,
-- pelo mesmo caminho, quando não há combate real) não reancora nada nem gera ADDON_ACTION_BLOCKED; as funções de bolsa
-- da Blizzard continuam seguras (os ganchos são posteriores). Depois, com a fixture na composição do mockup
-- 0.54.0: ícones das cenas bolsas_* e itens_lista pelo próprio cliente (C_Item.GetItemIconByID, dado local do
-- Item.db2, sem consulta ao servidor) para cada itemID real dos dados fictícios; o caminho escrito nos dados fica de
-- reserva. Antes, um nome de ícone que não existe no Retail deixava a casa vazia no print.
-- 0.55.1: o cliente devolve 134400 (INV_Misc_QuestionMark, a interrogação vermelha) para um itemID que não existe, e
-- vários itens dos dados fictícios têm ID inventado: a 0.54.0 trocava o caminho certo pela interrogação. Agora cada
-- ícone é conferido numa textura de prova escondida (SetTexture + GetTextureFileID/GetTexture, sem pedido ao servidor):
-- vale o primeiro candidato que o cliente desenha e que não é a interrogação, nesta ordem: ícone do itemID real, caminho
-- dos dados, reserva da classe do item (ICON_RESERVES, ícones conferidos nos prints aprovados do vendedor e das missões).
-- Sem candidato válido, fixture_icons reprova com o item. Vale para bolsas_*, itens_lista e janelas_bolsas.
local QUESTION_ICON = 134400
local ICON_RESERVES = { [0] = 133964, [2] = 134708, [3] = 134514, [4] = 133071, [7] = 132889, [9] = 134939, [12] = 134937,
    [15] = 133784, any = 132926 }
local iconProbe
local function drawable(icon)
    if icon == nil or icon == QUESTION_ICON or icon == "" then return false end
    if type(icon) == "string" and icon:lower():find("questionmark", 1, true) then return false end
    if not iconProbe then
        if type(UIParent) ~= "table" or type(UIParent.CreateTexture) ~= "function" then return true end
        iconProbe = UIParent:CreateTexture(nil, "BACKGROUND")
        iconProbe:SetSize(1, 1); iconProbe:SetAlpha(0); iconProbe:Hide()
    end
    iconProbe:SetTexture(nil)
    if not pcall(iconProbe.SetTexture, iconProbe, icon) then return false end
    -- Com GetTextureFileID, só um arquivo que o cliente resolveu vale (ID numérico); no pior caso o caminho cai na
    -- reserva conferida, nunca na interrogação.
    if type(iconProbe.GetTextureFileID) == "function" then
        local id = plain(iconProbe:GetTextureFileID())
        return type(id) == "number" and id > 0 and id ~= QUESTION_ICON
    end
    return plain(iconProbe:GetTexture()) ~= nil
end
function fixtureIcons(info, scene)
    local C = rawget(_G, "C_Item")
    local byID = C and C.GetItemIconByID
    local missing = {}
    for _, item in pairs(info or {}) do
        if type(item) == "table" then
            local candidates = {}
            if type(byID) == "function" and type(item.itemID) == "number" then
                local ok, icon = pcall(byID, item.itemID)
                if ok then candidates[#candidates + 1] = plain(icon) end
            end
            candidates[#candidates + 1] = item.icon
            candidates[#candidates + 1] = ICON_RESERVES[item.classID] or ICON_RESERVES.any
            candidates[#candidates + 1] = ICON_RESERVES.any
            local chosen
            for _, icon in ipairs(candidates) do if drawable(icon) then chosen = icon; break end end
            if chosen then item.icon = chosen else missing[#missing + 1] = tostring(item.name or item.itemID) end
        end
    end
    result({ scene = scene, check = "fixture_icons", passed = #missing == 0,
        detail = #missing > 0 and ("sem ícone do jogo: " .. table.concat(missing, ", ", 1, math.min(#missing, 6))) or nil })
end
-- (SelfTestFixtures.Bags: casas de consulta, nenhum item real usado, movido ou vendido), os prints das quatro
-- exibições da aba Bolsas e da aba Itens nos três tamanhos de texto, com repouso sem OnUpdate e fontes na escala física.
local BAG_MODES = { { id = "bolsas_por_bolsa", mode = "bag", sections = 4 }, { id = "bolsas_bolsa_unica", mode = "one", sections = 1 },
    { id = "bolsas_por_categoria", mode = "cat" }, { id = "bolsas_por_expansao", mode = "exp" } }
local BAG_SECURE_FUNCTIONS = { "OpenAllBags", "CloseAllBags", "ToggleAllBags", "OpenBackpack", "CloseBackpack", "ToggleBackpack",
    "OpenBag", "CloseBag", "ToggleBag" }
-- Marca do jogo e memória de itens vistos fictícias (0.56.4): nada toca no C_NewItems nem no conjunto real do
-- personagem. Toda casa com botão é "nova" para o jogo de mentira; a chave do item é a casa mais uma geração (generation
-- muda = o item saiu e voltou, GUID novo). memory guarda as chaves vistas.
local function fakeNewItems(BB)
    local fake = { marked = {}, removed = 0, generation = {}, memory = {}, added = 0 }
    local function at(bag, slot) return bag .. ":" .. slot end
    function fake.MarkAll(cells) for _, c in ipairs(cells) do fake.marked[at(c.bag, c.slot)] = true end end
    -- 0.57.1: com fake.guids, o cliente fictício dá GUID; até fake.ready, a casa só tem a reserva ("res...", não GUID).
    fake.source = {
        IsNew = function(bag, slot) return fake.marked[at(bag, slot)] == true end,
        Remove = function(bag, slot) if fake.marked[at(bag, slot)] then fake.removed = fake.removed + 1 end; fake.marked[at(bag, slot)] = nil end,
        Key = function(bag, slot)
            local base = (fake.generation[at(bag, slot)] or 1) .. "@" .. at(bag, slot)
            if fake.guids and not fake.ready then return "res" .. base, false end
            return "fake" .. base, fake.guids == true
        end,
        Guids = function() return fake.guids == true end,
    }
    fake.mem = {
        Has = function(key) return fake.memory[key] == true end,
        Add = function(key) if fake.memory[key] then return false end; fake.memory[key] = true; fake.added = fake.added + 1; return true end,
    }
    fake.previous = { source = BB.NewItemsSource(), memory = BB.SeenMemory() }
    BB.UseNewItems(fake.source); BB.UseSeenMemory(fake.mem)
    function fake.Restore() BB.UseNewItems(fake.previous.source); BB.UseSeenMemory(fake.previous.memory) end
    return fake
end
-- 0.56.3 e 0.56.4: item novo (BagButtons) com dados fictícios em duas casas seguras. Passar o mouse (BagButtons.Seen, o
-- que o gancho OnEnter chama) e fechar a bolsa tiram a marca e lembram a chave; reabrir não traz o brilho; depois de um
-- "relog" em que o jogo marca de novo os mesmos itens como novos, o brilho não volta; um item com GUID novo (saiu e
-- voltou) brilha de novo; a poda deixa só as chaves dos itens presentes. Com a janela fechada: o próximo Layout repinta
-- as casas com os dados reais.
local function newItemsCheck(record)
    local BB = addon.BagButtons
    local cells = {}
    for _, bag in ipairs(addon.BagAPI and addon.BagAPI.BagIDs() or {}) do
        for slot = 1, BB.CAPACITY[bag] or 0 do
            if #cells < 2 and BB.Button(bag, slot) then cells[#cells + 1] = { bag = bag, slot = slot, button = BB.Button(bag, slot) } end
        end
    end
    if #cells < 2 then record(nil, nil, "bag_new_items", false, "sem casas seguras para o teste"); return end
    local fake = fakeNewItems(BB)
    fake.MarkAll(cells)
    local steps = {}
    local ok, fault = pcall(function()
        local entry = { item = { icon = "Interface\\Icons\\INV_Misc_Bag_08", quality = 1 }, count = 1, isNew = true }
        local function paintAll() for _, c in ipairs(cells) do BB.Paint(c.bag, c.slot, entry, {}) end end
        local function marks() local n = 0; for _, c in ipairs(cells) do if c.button.NewItemTexture and c.button.NewItemTexture:IsShown() then n = n + 1 end end; return n end
        BB.Opened(); paintAll()
        steps[#steps + 1] = marks() == 2 and BB.SeenCount() == 2 or "duas casas novas não apareceram marcadas"
        local seen = BB.Seen(cells[1].bag, cells[1].slot)
        steps[#steps + 1] = seen and fake.added == 1 and not fake.source.IsNew(cells[1].bag, cells[1].slot) and marks() == 1 or "passar o mouse não tirou a marca"
        local closed = BB.Closed()
        steps[#steps + 1] = closed == 1 and next(fake.marked) == nil and fake.removed == 2 and fake.added == 2 or "fechar a bolsa não tirou a marca das casas vistas"
        BB.Opened(); paintAll()
        steps[#steps + 1] = marks() == 0 and BB.SeenCount() == 0 or "a marca voltou ao reabrir"
        BB.Closed()
        -- Relog: o jogo marca de novo os dois itens como novos; o NerdWow lembra que já foram vistos.
        fake.MarkAll(cells)
        BB.Opened(); paintAll()
        steps[#steps + 1] = marks() == 0 or "o brilho voltou depois do relog com o jogo marcando de novo"
        -- O primeiro item saiu e voltou (GUID novo): brilha de novo; o outro continua sem brilho.
        fake.generation[cells[1].bag .. ":" .. cells[1].slot] = 2
        paintAll()
        steps[#steps + 1] = marks() == 1 and cells[1].button.NewItemTexture:IsShown() or "item com GUID novo não voltou a brilhar"
        BB.Closed()
        -- Poda: só ficam as chaves presentes nas bolsas.
        local N = addon.NewItemsSeen
        local set = N.Decode("a;b;c")
        local removed = N.Prune(set, { a = true, d = true })
        steps[#steps + 1] = removed == 2 and set.a == true and N.Count(set) == 1 and N.Encode(set) == "a" or "a poda não deixou só as chaves presentes"
    end)
    fake.Restore()
    local why
    for _, step in ipairs(steps) do if step ~= true then why = step end end
    record(nil, nil, "bag_new_items", ok and why == nil and #steps == 7, ok and (why or "") or tostring(fault))
end
-- 0.57.1: brilho preso ao entrar no mundo (Dev/Bolsa-e-Comércio.md, "Brilho preso ao entrar no mundo"). Marca e memória
-- fictícias em duas casas seguras postas, com a janela fechada (como no desenho prévio da entrada no mundo):
--   1. o jogo diz "novo" por um instante: as duas acendem (a regra autoriza naquele instante);
--   2. o jogo deixa de dizer "novo": o evento de bolsa (NewItemsAPI.Changed) apaga as duas, sem redesenhar a janela;
--   3. GUID atrasado: o jogo diz "novo", mas a casa só tem a reserva, que não está na memória: nada acende e as duas
--      esperam o GUID;
--   4. o GUID chega (BagButtons.Recheck, o que a espera do GUID chama): a casa já vista continua apagada e só a outra
--      acende, sem região alguma acesa sem autorização.
local function glowCheck(record)
    local BB = addon.BagButtons
    local cells = {}
    for _, bag in ipairs(addon.BagAPI and addon.BagAPI.BagIDs() or {}) do
        for slot = 1, BB.CAPACITY[bag] or 0 do
            local button = BB.Button(bag, slot)
            if #cells < 2 and button and BB.Placed(button) and button:IsShown() then cells[#cells + 1] = { bag = bag, slot = slot, button = button } end
        end
    end
    if #cells < 2 then record(nil, nil, "bag_glow_relog", false, "sem duas casas postas para o teste"); return end
    local fake = fakeNewItems(BB)
    local steps = {}
    local ok, fault = pcall(function()
        local entry = { item = { icon = "Interface\\Icons\\INV_Misc_Bag_08", quality = 1 }, count = 1 }
        local function paintAll() for _, c in ipairs(cells) do BB.Paint(c.bag, c.slot, entry, {}) end end
        local function lit(c) return BB.GlowAt(c.bag, c.slot) ~= nil or (c.button.NewItemTexture and c.button.NewItemTexture:IsShown()) end
        local function count() local n = 0; for _, c in ipairs(cells) do if lit(c) then n = n + 1 end end; return n end
        local function clean() for _, c in ipairs(cells) do local _, bad = BB.GlowAt(c.bag, c.slot); if bad then return false end end; return true end
        BB.Closed()
        fake.MarkAll(cells); paintAll()
        steps[#steps + 1] = count() == 2 or "o item novo não acendeu no instante em que o jogo o marcava"
        fake.marked = {}
        addon.NewItemsAPI.Changed()
        steps[#steps + 1] = count() == 0 and clean() or "o brilho ficou preso depois que o jogo deixou de marcar"
        fake.guids, fake.ready = true, false
        fake.memory["fake1@" .. cells[1].bag .. ":" .. cells[1].slot] = true
        fake.MarkAll(cells); BB.Opened(); paintAll()
        steps[#steps + 1] = count() == 0 and BB.Waiting() >= 2 or string.format("acendeu antes do GUID (%d casas, %d esperando)", count(), BB.Waiting())
        fake.ready = true
        BB.Recheck()
        steps[#steps + 1] = count() == 1 and lit(cells[2]) and not lit(cells[1]) and clean() and BB.Waiting() == 0
            or "a chegada do GUID não repintou só a casa não vista"
        BB.Closed()
    end)
    fake.Restore()
    local why
    for _, step in ipairs(steps) do if step ~= true then why = step end end
    record(nil, nil, "bag_glow_relog", ok and why == nil and #steps == 4, ok and (why or "") or tostring(fault))
end
-- 0.57.1: nenhuma região de brilho visível sem a regra autorizar, nos botões reais da cena aberta. Depois, o template
-- acende sozinho numa casa posta (BattlepayItemTexture visível, como ele nasce, e newitemglowAnim tocando): fechar e
-- reabrir a bolsa não deixa nada aceso sem autorização.
local function glowSceneCheck(record, reopen)
    local BB = addon.BagButtons
    local audit = BB.GlowAudit()
    record(nil, nil, "bag_glow_authorized", audit.unauthorized == 0,
        string.format("%d casas com brilho, %d sem autorização: %s", audit.lit, audit.unauthorized, table.concat(audit.list, "; ")))
    local probe
    for _, bag in ipairs(addon.BagAPI and addon.BagAPI.BagIDs() or {}) do
        for slot = 1, BB.CAPACITY[bag] or 0 do
            local button = BB.Button(bag, slot)
            if not probe and button and BB.Placed(button) and button:IsShown() and button.BattlepayItemTexture and button.newitemglowAnim then probe = button end
        end
    end
    if not probe then record(nil, nil, "bag_glow_template", false, "sem casa posta com as regiões do template"); return end
    probe.BattlepayItemTexture:Show(); probe.newitemglowAnim:Play()
    local reopened = reopen()
    local after = BB.GlowAudit()
    record(nil, nil, "bag_glow_template", reopened and after.unauthorized == 0 and not probe.BattlepayItemTexture:IsShown()
        and not probe.newitemglowAnim:IsPlaying(),
        string.format("reaberta %s; %d casas sem autorização: %s", tostring(reopened), after.unauthorized, table.concat(after.list, "; ")))
end
-- 0.56.4: cada caminho de fechamento marca como vistos os itens novos mostrados naquela abertura: Esc, tecla B,
-- CloseAllBags (vendedor, banco, correio, troca), o × da janela, a troca de aba e a saída do jogo com a bolsa aberta
-- (PLAYER_LOGOUT). Janela real, marca e memória fictícias; duas casas recebem um item fictício novo depois de abrir, e
-- toda casa que a janela pintar também conta como nova. CloseAllBags não é chamado: chamá-lo pelo addon contamina a
-- sessão (pede /reload); o caminho testado é BagWindow.Close, o que o gancho posterior do CloseAllBags chama.
local function closingPathsCheck(record)
    local UI, Bag, BB = addon.BagsWindowUI, addon.BagWindow, addon.BagButtons
    local cells = {}
    for _, bag in ipairs(addon.BagAPI and addon.BagAPI.BagIDs() or {}) do
        for slot = 1, BB.CAPACITY[bag] or 0 do if BB.Button(bag, slot) then cells[#cells + 1] = { bag = bag, slot = slot } end end
    end
    if #cells < 2 then record(nil, nil, "bag_new_items_close", false, "sem casas seguras para o teste"); return end
    local entry = { item = { icon = "Interface\\Icons\\INV_Misc_Bag_08", quality = 1 }, count = 1, isNew = true }
    local paths = {
        { "esc", function() UI.Key(UI.Surface().root, "ESCAPE") end },
        { "b", function() Bag.ClickBinding("OPENALLBAGS") end },
        { "closeallbags", function() Bag.Close() end },
        { "x", function() local close = UI.Surface().window.close; close:GetScript("OnClick")(close, "LeftButton") end },
        { "aba", function() UI.SetTab("items") end },
        { "logout", function() UI.LoggingOut() end },
    }
    for _, path in ipairs(paths) do
        local fake = fakeNewItems(BB)
        fake.MarkAll(cells)
        local ok, fault = protect(function()
            UI.Toggle(true, "bags"); wait(API.SETTLE)
            if not (UI.IsShown() and UI.Tab() == "bags") then return "a aba Bolsas não abriu" end
            for index = 1, 2 do BB.Paint(cells[index].bag, cells[index].slot, entry, {}) end
            local shownNew = BB.SeenCount()
            if shownNew < 2 then return string.format("só %d casas novas mostradas", shownNew) end
            path[2]()
            wait(API.SETTLE)
            local passed = fake.added == shownNew and fake.removed == shownNew and BB.SeenCount() == 0
            return passed or string.format("%d mostrados; %d lembrados, %d marcas tiradas", shownNew, fake.added, fake.removed)
        end)
        fake.Restore()
        if UI.IsShown() then UI.Toggle(false); wait(API.SETTLE) end
        result({ scene = "bolsas", check = "bag_new_items_close", region = path[1], passed = ok and fault == true,
            detail = (not ok or fault ~= true) and tostring(fault) or nil })
    end
end
local function bagsLive(record)
    local UI, Bag, BB, Sentinel = addon.BagsWindowUI, addon.BagWindow, addon.BagButtons, addon.SentinelAPI
    local function blocked() local s = Sentinel and Sentinel.State and Sentinel.State(); return s and s.blocked or 0 end
    local function shownBags() return UI.IsShown() and UI.Tab() == "bags" end
    -- Atalhos: cada tecla de bolsa aponta para o botão do NerdWow.
    local checks = Bag.CheckBindings(true)
    if not checks then record(nil, nil, "bag_binding", false, "API de atalhos indisponível") end
    for _, check in ipairs(checks or {}) do
        result({ scene = "bolsas", check = "bag_binding", region = check.key, detail = check.command, passed = check.passed })
    end
    -- B (OPENALLBAGS): abre na aba Bolsas, mesmo com a janela deixada na aba Itens; de novo, fecha.
    UI.Toggle(true, "items"); UI.Toggle(false); wait(API.SETTLE)
    Bag.ClickBinding("OPENALLBAGS")
    local opened = waitFor(shownBags, 3)
    record(nil, nil, "bag_key_opens_bags", opened, "B não abriu a aba Bolsas (aba " .. tostring(UI.Tab()) .. ")")
    record(nil, nil, "native_bags_hidden", Bag.NativeHidden() and not blizzardBagVisible(), "bolsa padrão da Blizzard visível")
    if addon.ReplacedFrames then
        local passed,detail,_,unknown=addon.ReplacedFrames.Audit()
        for _,item in ipairs(unknown or {}) do
            run.writer.Skip({scene="bolsas",check="native_unverifiable",detail=item})
        end
        record(nil,nil,"replaced_off",passed,detail)
    end
    -- Botões seguros: um para cada casa do personagem atual, criados fora de combate.
    local missing = addon.BagButtons.Missing()
    record(nil, nil, "secure_buttons", BB.Ready() and #missing == 0 and BB.Count() > 0,
        string.format("%d botões; sem botão: %s", BB.Count(), table.concat(missing, ", ", 1, math.min(#missing, 8))))
    record(nil, nil, "secure_cells_shown", UI.Surface().secure == true, "a aba Bolsas não usou as casas seguras")
    glowSceneCheck(record, function()
        UI.Toggle(false); wait(API.SETTLE)
        UI.Toggle(true, "bags")
        return waitFor(shownBags, 3)
    end)
    Bag.ClickBinding("OPENALLBAGS")
    if waitFor(function() return not UI.IsShown() end, 3) then newItemsCheck(record); glowCheck(record); closingPathsCheck(record) end
    record(nil, nil, "bag_key_closes", waitFor(function() return not UI.IsShown() end, 3), "B não fechou a janela")
    -- Aberturas do jogo: OpenAllBags (vendedor, banco, correio) abre a aba Bolsas; CloseAllBags fecha.
    if NerdWowSelfTestOpenNativeBags() then
        local game = waitFor(shownBags, 3)
        record(nil, nil, "game_open_bags", game and not blizzardBagVisible(), "OpenAllBags não abriu a aba Bolsas no lugar da bolsa padrão")
        NerdWowSelfTestCloseNativeBags()
        record(nil, nil, "game_close_bags", waitFor(function() return not UI.IsShown() end, 3), "CloseAllBags não fechou a janela")
    end
    -- Combate: abrir, fechar e abrir de novo só mostram e escondem; nada é reancorado nem bloqueado.
    local real = InCombatLockdown()
    local mark, placed = blocked(), BB.Placements()
    if not real then UI.SimulateCombatForTest(true) end
    Bag.ClickBinding("OPENALLBAGS"); local inOpen = shownBags()
    Bag.ClickBinding("OPENALLBAGS"); local inClose = not UI.IsShown()
    Bag.ClickBinding("OPENALLBAGS"); local again = shownBags()
    local still = BB.Placements() == placed
    if not real then UI.SimulateCombatForTest(false) end
    Bag.ClickBinding("OPENALLBAGS"); wait(API.SETTLE)
    local after = blocked() - mark
    record(nil, nil, "combat_toggle", inOpen and inClose and again and still and after == 0,
        string.format("%s; abriu %s, fechou %s, reabriu %s; reancoradas %d; bloqueios %d", real and "combate real" or "combate simulado",
            tostring(inOpen), tostring(inClose), tostring(again), BB.Placements() - placed, after))
    -- Fora de combate: abrir e fechar sem bloqueio.
    mark = blocked()
    Bag.ClickBinding("OPENALLBAGS"); wait(API.SETTLE); Bag.ClickBinding("OPENALLBAGS"); wait(API.SETTLE)
    record(nil, nil, "toggle_unblocked", blocked() == mark and not UI.IsShown(), string.format("%d bloqueios", blocked() - mark))
    -- Ganchos posteriores: as funções de bolsa da Blizzard continuam seguras (sem taint do NerdWow).
    local tainted = {}
    local secure = rawget(_G, "issecurevariable")
    for _, name in ipairs(BAG_SECURE_FUNCTIONS) do
        if type(rawget(_G, name)) == "function" and type(secure) == "function" and not secure(name) then tainted[#tainted + 1] = name end
    end
    record(nil, nil, "bag_functions_secure", type(secure) == "function" and #tainted == 0, "contaminadas: " .. table.concat(tainted, ", "))
end
local function chatScene()
    local ui=addon.ChatUI
    if not ui or not UIParent then return end
    local names={"geral","guilda","grupo","sussurros","comercio","escrita","canal","recusa","conversas","etiquetas","compacto","sistema","sistema_menor"}
    for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
        run.deps.Settings.Set("textSize",size)
        for i,name in ipairs(names) do
            local scene="chat_"..name
            local frame,tab,notice,list=ui.UseFixture(i)
            wait(API.SETTLE)
            local ok=frame:IsShown() and ui.Unread()>0 and (i~=1 or #tab.rows==addon.Chat.LIMIT and notice)
                and (i~=4 or tab.protected)
                and (i<12 or #tab.rows==#ui.SystemSample and tab.mark~=nil and tab.counts.sistema==2)
            result({scene=scene,textSize=size,check="chat_state",passed=ok})
            if i>11 then
                -- A janela menor tem mensagem com mais de uma linha: é ela que prova o alinhamento.
                local shown,long,clear=list.Measure()
                result({scene=scene,textSize=size,check="chat_align",passed=shown>0 and clear and (i==12 or long>0),
                    detail=string.format("%d mensagens à vista, %d com mais de uma linha, coluna de %.1f",shown,long,list.column)})
            end
            measure(scene,size,frame)
            shot(scene,size,frame)
        end
    end
    ui.UseFixture(nil)
end
local function bagsScene(scene)
    local deps, UI = run.deps, addon.BagsWindowUI
    local function record(id, size, check, passed, detail)
        result({ scene = id or "bolsas", textSize = size, check = check, passed = passed == true, detail = not passed and detail or nil })
    end
    if not UI or not addon.BagWindow or not addon.BagButtons or type(CreateFrame) ~= "function" or not rawget(_G, "C_Container") then
        run.writer.Skip({ scene = scene.id, check = "opened", detail = "bolsas indisponíveis neste cliente" }); return
    end
    local keys = { "bagView", "bagSort", "bagEmpty", "bagSlotSize", "invSort" }
    local saved = {}
    for _, key in ipairs(keys) do saved[key] = deps.Settings.Read(key) end
    useBag({ bagEnabled = true })
    run.variant = nil -- as cenas bolsas_* e itens_lista só existem com a troca ligada: sem variante no nome do print.
    if anyNativeBag() then NerdWowSelfTestCloseNativeBags(); wait(API.SETTLE) end
    deps.Settings.Set("bagView", "bag"); deps.Settings.Set("bagSort", "pos"); deps.Settings.Set("bagEmpty", true)
    deps.Settings.Set("bagSlotSize", 100); deps.Settings.Set("invSort", "type")
    -- 0.54.0: filtros salvos de exemplo na aba Itens (os do jogador voltam no fim, com as outras preferências).
    deps.Settings.Set("invFilters", addon.ItemSearch.EncodeSaved({ { name = "Tecidos", query = "tecido" },
        { name = "Raros da conta", query = "q:raro" }, { name = "Lixo", query = "lixo" } }))
    run.bagsOpened = UI
    bagsLive(record)
    if not run then return end
    local fixture = addon.SelfTestFixtures.Bags()
    fixtureIcons(fixture.info, "bolsas")
    UI.UseFixture(fixture)
    for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme = useTheme()
        deps.Settings.Set("textSize", size); deps.Settings.Set("themeAuto", false); deps.Settings.Set("theme", theme)
        local defaults = deps.Profiles and deps.Profiles.Pieces()
        for _, m in ipairs(BAG_MODES) do
            deps.Settings.Set("bagView", m.mode)
            UI.Toggle(true, "bags"); UI.SetPlace("bags", fixture.me.guid); wait(API.SETTLE)
            local s = UI.Surface()
            checkTheme(m.id, size, s.theme)
            local opened = s.shown == true and call(s.frame, "IsVisible") == true and s.tab == "bags"
            record(m.id, size, "opened", opened, "aba Bolsas escondida")
            if opened then
                local layout = s.layouts and s.layouts[1] or {}
                local sections = #(layout.sections or {})
                record(m.id, size, "bags_sections", m.sections and sections == m.sections or not m.sections and sections > 1, sections .. " seções")
                local sum = s.summary or {}
                record(m.id, size, "bags_summary", sum.used == 26 and sum.capacity == 84 and sum.junk and sum.junk.stacks == 2,
                    string.format("%s de %s espaços; lixo %s", tostring(sum.used), tostring(sum.capacity), tostring(sum.junk and sum.junk.stacks)))
                record(m.id, size, "bags_consult_only", s.secure == false, "a fixture não pode usar casas seguras")
                measure(m.id, size, s.root, nil, nil, s.window)
                shot(m.id, size, s.frame)
                -- 0.56.2: no fim da rolagem, a última bolsa aparece inteira: no tamanho padrão e com a janela reduzida ao
                -- mínimo (a grade rola mais e o corpo vira tela rolável). A camada padrão volta antes do próximo modo.
                local whole, why = UI.ScrollEndAudit()
                record(m.id, size, "bags_scroll_end", whole, why)
                local resize = s.window and s.window.resize
                if resize and defaults and resize.Begin({ B = true, R = true }) then
                    resize.Move(-6000, -6000)
                    resize.End(false); wait(API.SETTLE)
                    whole, why = UI.ScrollEndAudit()
                    record(m.id, size, "bags_scroll_end_min", whole, why)
                    -- 0.56.3: no fim da rolagem da janela mínima, a seção no alto da grade mostra o título (no lugar
                    -- ou no cabeçalho fixo, quando a bolsa é mais alta que a parte visível).
                    local stuck, stuckWhy = UI.StickyAudit()
                    record(m.id, size, "bags_sticky_header", stuck, stuckWhy)
                    deps.Profiles.SetPieces(defaults); wait(API.SETTLE)
                else
                    record(m.id, size, "bags_scroll_end_min", false, "redimensionar indisponível")
                end
                UI.Scroll(-1e9)
            end
        end
        UI.SetTab("items"); wait(API.SETTLE)
        local s = UI.Surface()
        checkTheme("itens_lista", size, s.theme)
        local opened = s.shown == true and call(s.frame, "IsVisible") == true and s.tab == "items"
        record("itens_lista", size, "opened", opened, "aba Itens escondida")
        if opened then
            local first = s.rows and s.rows[1] and s.rows[1].item
            record("itens_lista", size, "items_rows", s.rows ~= nil and #s.rows > 10 and first ~= nil, tostring(s.rows and #s.rows) .. " itens")
            measure("itens_lista", size, s.root, nil, nil, s.window)
            shot("itens_lista", size, s.frame)
            frostShots("itens_lista", size, s.root, s.frame, s.window)
        end
        UI.SetTab("bags")
    end
    -- Busca e filtros da aba Itens (uma vez): "Em breve" desligado, nunca com contagem falsa; erro de sintaxe claro.
    UI.SetTab("items"); UI.Query("prof:alfaiataria -lugar:bando")
    local names = {}
    for _, r in ipairs(UI.Surface().rows or {}) do names[#names + 1] = (r.item.name or "?") .. "=" .. r.total end
    local got = table.concat(names, "|")
    record("itens_lista", nil, "items_query", got == "Fio Ondulante (exemplo)=212|Fragmento Volátil (exemplo)=12|Tecido de Lã=320|Tecido de Linho=90|Tecido de Seda=80", got)
    UI.Query("(tecido")
    local err = UI.Surface()
    record("itens_lista", nil, "items_error", err.error ~= nil and #(err.rows or {}) == 0, "parêntese aberto sem erro claro")
    UI.Query("")
    local soon = 0
    for _, b in ipairs(UI.Surface().controls or {}) do
        if b.accountDisabled and type(b.description) == "string" and b.description:find("Em breve", 1, true) then soon = soon + 1 end
    end
    record("itens_lista", nil, "items_soon_disabled", soon >= 1, soon .. " filtros em breve desligados")
    UI.Toggle(false)
    run.writer.ProfessionEvidence(addon.ProfessionsAPI.Bytes())
    if run.writer.NewItemsEvidence and addon.NewItemsAPI then run.writer.NewItemsEvidence(addon.NewItemsAPI.Bytes(),addon.NewItemsAPI.Count()) end
    local professions=addon.SelfTestFixtures.ProfessionBags()
    fixtureIcons(professions.info,"profissoes_lista")
    local professionsIcons=true
    for _,char in ipairs(professions.chars) do
        for _,group in pairs(char.groups) do
            if not drawable(group.icon) then group.icon=ICON_RESERVES.any end
            if not drawable(group.icon) then professionsIcons=false end
        end
    end
    record("profissoes_lista",nil,"fixture_profession_icons",professionsIcons)
    UI.UseFixture(professions)
    for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme=useTheme()
        deps.Settings.Set("textSize",size); deps.Settings.Set("themeAuto",false); deps.Settings.Set("theme",theme)
        UI.Toggle(true,"professions"); wait(API.SETTLE)
        local surface=UI.Surface()
        local opened=surface.shown and surface.tab=="professions"
        record("profissoes_lista",size,"opened",opened)
        if opened then
            checkTheme("profissoes_lista",size,surface.theme)
            local model=surface.professionModel
            local selected=surface.professions and surface.professions.entry
            record("profissoes_lista",size,"recipe_count",model and model.count==13)
            record("profissoes_lista",size,"craftable",selected and selected.id==17187 and selected.craftable==4 and selected.own==0)
            record("profissoes_lista",size,"shopping",model and model.tracked==2 and model.missing>0)
            -- 0.56.2: ícones de item (reagentes, cabeçalho de profissão e perícias) com o vão das linhas do kit até o texto.
            local checked,touching,worst=0,0,nil
            for _,b in ipairs(surface.controls or {}) do
                if b.accountItemIcon and b:IsShown() and b.icon and b.icon:IsShown() and b.label and b.label:IsShown() then
                    local iconRight,textLeft,height=b.icon:GetRight(),b.label:GetLeft(),b:GetHeight()
                    if iconRight and textLeft and height and height>0 then
                        checked=checked+1
                        local gap=(textLeft-iconRight)/height
                        worst=math.min(worst or gap,gap)
                        if gap<addon.Window.Kit.ROW_ICON_GAP-.005 then touching=touching+1 end
                    end
                end
            end
            record("profissoes_lista",size,"profession_icon_gap",checked>0 and touching==0,
                string.format("%d de %d ícones abaixo do vão de %.2f × altura (menor %.3f)",touching,checked,addon.Window.Kit.ROW_ICON_GAP,worst or -1))
            measure("profissoes_lista",size,surface.root,nil,nil,surface.window)
            shot("profissoes_lista",size,surface.frame)
            local before=UI.Surface().refreshes
            wait(API.SETTLE*2)
            record("profissoes_lista",size,"idle_redraw",type(before)=="number" and UI.Surface().refreshes==before)
        end
    end
    UI.Toggle(false)
    UI.UseFixture(nil)
    run.bagsOpened = nil
    local overview=addon.ProfessionWindow
    if overview then
        run.professionOpened=overview
        for _,kind in ipairs({"completo","sem_principal","sem_registro","muitos"}) do
            for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
                deps.Settings.Set("textSize",size)
                overview.UseFixture(addon.SelfTestFixtures.ProfessionOverview(kind))
                local opened=overview.Toggle(true)
                wait(API.SETTLE)
                local s=overview.Surface()
                local c=s.character
                local scene="profissoes_visao_"..kind
                record(scene,size,"opened",opened and s.frame~=nil and c~=nil)
                if opened and s.frame then
                    record(scene,size,"overview_state",c and (kind=="sem_registro" and not c.read
                        or kind=="sem_principal" and c.read and #c.cards==3
                        or kind=="muitos" and s.maxOffset>0
                        or kind=="completo" and s.card and #s.card.skills>1) or false)
                    shot(scene,size,s.frame)
                end
                overview.Toggle(false); overview.UseFixture(nil)
            end
        end
        run.professionOpened=nil
    end
    for _, key in ipairs(keys) do if saved[key] ~= nil then deps.Settings.Set(key, saved[key]) end end
end

-- 0.28.0: organização dos bancos com o banco de exemplo (SelfTestFixtures.OrganizeSample: três abas do Bando de Guerra,
-- itens e personagens fictícios; o banco real não é lido nem movido e Executar recusa). 0.33.0: a aba Organizar virou a
-- janela do organizador (Tela 9), percorrida seção a seção. 0.53.0: a grade da aba Bolsas antiga (itens_conta_bolsas)
-- saiu com a janela Itens da conta; a aba Bolsas nova é a cena bolsas. Confere o plano (movimentos, pilhas
-- que se juntam, o que sai do lugar e as contas da 0.31.0: fica, sobras, espera a guilda), as tarefas de outros personagens
-- e o teclado; prints nos três tamanhos de texto.
local function organizeScene(scene)
    local deps, Inv, Org = run.deps, addon.AccountInventoryAPI, addon.BankOrganizerAPI
    local function record(name, size, check, passed, detail)
        result({ scene = name, textSize = size, check = check, passed = passed == true, detail = not passed and detail or nil })
    end
    if not Inv or not Org or not addon.BankOrganizerWindow or not Inv.Store() or type(CreateFrame) ~= "function" or not rawget(_G, "C_Container") then
        run.writer.Skip({ scene = scene.id, check = "opened", detail = "organização dos bancos indisponível neste cliente" }); return
    end
    local store, data = addon.SelfTestFixtures.InventoryStore((type(GetServerTime) == "function" and GetServerTime()) or 0)
    Inv.UseStoreForTest(store, data.info)
    local sample = addon.SelfTestFixtures.OrganizeSample()
    Org.UseSampleForTest(sample)
    for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
        local theme = useTheme()
        deps.Settings.Set("textSize", size); deps.Settings.Set("themeAuto", false); deps.Settings.Set("theme", theme)
        -- 0.33.0: janela do organizador (Tela 9) com o banco de exemplo: as cinco seções, com print de cada uma.
        local Win = addon.BankOrganizerWindow
        Org.MakePlan("warband", "organize")
        for _, section in ipairs({ "mapa", "aba", "categorias", "previa", "exec" }) do
            local id = "organizador_" .. section
            local originalPlan
            if section=="mapa" then
                originalPlan=Org.Plan()
                Org.UseSampleForTest(addon.SelfTestFixtures.OrganizeMapSample())
                local scope=Org.Scope("warband","organize")
                Org.SetPlanForTest(addon.BankOrganizer.Plan(scope),scope)
            end
            Win.Open(section); Win.Scroll(-(Win.Surface().scroll or 0)); wait(API.SETTLE)
            local w = Win.Surface()
            checkTheme(id, size, w.theme)
            record(id, size, "organizer_section", w.shown == true and w.section == section and #w.focusables > 0,
                "seção " .. tostring(w.section) .. ", " .. tostring(#(w.focusables or {})) .. " controles")
            if section == "exec" then
                local plan = Org.Plan()
                local text = {}
                for _, line in ipairs(w.lines or {}) do text[#text + 1] = line.text end
                text = table.concat(text, "\n")
                -- 0.29.0: o que a aba não aceita sai primeiro (a pedra sem categoria vai à aba de Diversos).
                record(id, size, "organize_plan", plan ~= nil and plan.moves > 0 and plan.failure == nil and text:find("pilhas se juntam", 1, true) ~= nil,
                    "plano: " .. tostring(plan and plan.moves) .. " · " .. tostring(plan and plan.failure))
                -- 0.34.1: a tarefa nos dados da lista e no texto desenhado e visível (rola até as tarefas e volta ao topo; com
                -- texto grande elas ficam abaixo da área visível).
                local inData = false
                for _, task in ipairs(w.tasks or {}) do if task.owner == "Lunaris" and task.text:find("Lunaris: levar", 1, true) then inData = true end end
                Win.Scroll((w.tasksY or 0) - (w.scroll or 0))
                local shown = false
                local ws = Win.Surface()
                for i = 1, 30 do
                    local fs = ws.fs["exec.task" .. i]
                    if fs and ws.used[fs] and fs:IsShown() and (fs:GetText() or ""):find("Lunaris: levar", 1, true) then shown = true end
                end
                Win.Scroll(-1e6)
                record(id, size, "organize_tasks", inData and shown,
                    inData and "a tarefa de Lunaris não aparece na Execução" or "sem a tarefa de Lunaris nos dados da lista")
                -- O transporte começa pelo botão Pegar no banco.
                local head = Win.Text("exec.trh") or ""
                record(id, size, "organize_transport", head:find("Levar para a guilda", 1, true) ~= nil and Win.Text("exec.trfree") ~= nil,
                    "bloco do transporte ausente: " .. head)
            end
            if section == "mapa" then
                -- 0.34.0: o organizador no banco da guilda, por guilda (a amostra está em Organizar tudo).
                local p = w.pill["mapa.gmode.tudo"]
                record(id, size, "organize_guild_mode", p ~= nil and w.used[p] == true and p.selected == true and w.pill["mapa.gmode.nao"] ~= nil,
                    "seletor da guilda ausente no Mapa")
                local card,chip,state,count=false,false,false,false
                local function checkCards(surface)
                    for key,fs in pairs(surface.fs) do
                        if surface.used[fs] and fs:IsShown() then
                            card=card or key:find("^mapa%.tname%.")~=nil
                            chip=chip or key:find("^mapa%.chip%.")~=nil
                            state=state or key:find("^mapa%.state%.")~=nil
                            count=count or key:find("^mapa%.tstat%.")~=nil
                        end
                    end
                end
                checkCards(w)
                if not (card and chip and state and count) then
                    local first
                    for key,fs in pairs(w.fs) do
                        if w.used[fs] and key:find("^mapa%.chip%.") and (not first or fs.ly<first) then first=fs.ly end
                    end
                    if first then
                        Win.Scroll(math.max(0,first-80)-w.scroll)
                        checkCards(Win.Surface())
                        Win.Scroll(-1e6)
                        w=Win.Surface()
                    end
                end
                record(id,size,"organize_map_cards",card and chip and state and count,"cartão, chip, etiqueta ou ocupação ausente")
                record(id,size,"organize_map_footer",w.pill["foot.previa"]:IsShown() and w.pill["foot.go"]:IsShown() and
                    w.fs["foot.sum"]:IsShown(),"rodapé incompleto")
            end
            measure(id, size, w.root, nil, nil, w.window)
            shot(id, size, w.frame)
            if section=="mapa" then
                Org.UseSampleForTest(sample)
                if originalPlan then Org.SetPlanForTest(originalPlan,originalPlan.scope)
                else Org.MakePlan("warband","organize") end
            end
        end
        -- 0.34.0: grade da categoria com ordem manual (sem gravar no perfil: a amostra guarda a ordem nela mesma) e o transporte
        -- em "Só listar".
        Win.Open("categorias"); Win.SetCategoryForTest("min"); wait(API.SETTLE)
        if size==addon.SelfTest.TEXT_SIZES[1] then
            local steel=Win.CheckSampleSteel()
            for _,method in ipairs({"cursor","shift","link","cheia"}) do
                record("organizador_categorias",size,"organize_steel_"..method,steel[method],
                    "Barra de aço: edição, destino ou número de abas incorreto")
            end
            local pages=Win.CheckSamplePages()
            for _,name in ipairs({"two","migration","iron","plan","drag","shortcut","single","full","empty"}) do
                record("organizador_categorias",size,"organize_pages_"..name,pages[name],"desenho por aba real: "..name)
            end
            local search=Win.CheckSampleSearch(wait)
            for _,name in ipairs({"accent","partial","multiple","cold","empty"}) do
                record("organizador_categorias",size,"organize_search_"..name,search[name],"busca por nome: "..name)
            end
            local before=Org.Model()
            local beforePlan=Org.Plan()
            local held,returned=true,false
            local accepted=Win.ReceiveSampleCategoryItem(function()
                if held then return "item",2147483001,"|Hitem:2147483001|h[Item de exemplo]|h" end
            end,function() held=false; returned=true end)
            local edited=Org.Model().edits.min
            local found=false
            for _,id in ipairs(edited and edited.plus or {}) do if id==2147483001 then found=true end end
            record("organizador_ordem",size,"organize_category_cursor",accepted and returned and not held and found,
                "o item fictício não entrou na categoria ou ficou no cursor simulado")
            Org.SetModel(before)
            if beforePlan then Org.SetPlanForTest(beforePlan,beforePlan.scope) end
        end
        -- 0.57.0: categoria personalizada nova, sem aba ligada: aviso, Editar a aba e a lista que recebe itens pelos cinco
        -- caminhos; ao ligar uma aba, os itens entram no desenho. Amostra fictícia, perfil intacto; print nos três tamanhos.
        local newChecks, linkNew, restoreNew = Win.SampleNewCategory(wait)
        if newChecks then
            local ok, fault = protect(function()
                for _, name in ipairs({ "created", "notice", "cursor", "shift", "link", "id", "search", "include", "select", "take", "back", "button",
                    "draft", "arrange" }) do
                    record("organizador_categoria_nova", size, "organize_new_" .. name, newChecks[name] == true, "categoria nova sem aba: " .. name)
                end
                local wn = Win.Surface()
                local offset=math.max(0,math.min(wn.maxScroll,(wn.noTabY or 0)-8))
                Win.Scroll(offset-wn.scroll); wait(API.SETTLE)
                wn = Win.Surface()
                checkTheme("organizador_categoria_nova", size, wn.theme)
                measure("organizador_categoria_nova", size, wn.root, nil, nil, wn.window, {organizador=offset})
                shot("organizador_categoria_nova", size, wn.frame, {organizador=offset})
                Win.Scroll(-1e6)
                record("organizador_categoria_nova", size, "organize_new_linked", linkNew() == true,
                    "ao ligar a aba, o rascunho não virou a página dela com os itens nas mesmas casas")
            end)
            restoreNew()
            if not ok then record("organizador_categoria_nova", size, "organize_new_linked", false, tostring(fault)) end
            Win.SetCategoryForTest("min"); wait(API.SETTLE)
        else
            record("organizador_categoria_nova", size, "organize_new_created", false, "sem amostra do organizador")
        end
        local ids = {}
        for _, b in pairs(Win.Surface().objs.gcell or {}) do if Win.Surface().used[b] then ids[b.index] = b.itemID end end
        if #ids >= 2 then Org.Reorder("min", ids, ids[#ids], 1) end
        Win.SetCategoryForTest("min"); wait(API.SETTLE)
        local wo = Win.Surface()
        checkTheme("organizador_ordem", size, wo.theme)
        record("organizador_ordem", size, "organize_manual_order", #ids < 2 or (Win.Text("cat.manual") == "desenho seu" and Org.HasManualOrder("min")),
            "a grade não mostrou a ordem manual (" .. #ids .. " itens)")
        measure("organizador_ordem", size, wo.root, nil, nil, wo.window)
        shot("organizador_ordem", size, wo.frame)
        local nativeCursor = rawget(_G, "GetCursorInfo")
        local cursorEmpty = nativeCursor and nativeCursor() == nil
        local dragIconShown
        if #ids >= 1 and cursorEmpty then
            Win.DragForTest(1, 17, function(shown)
                dragIconShown = shown
                cursorEmpty = cursorEmpty and nativeCursor() == nil
            end)
        end
        local drawn = Win.Surface()
        local offset=math.max(0,math.min(drawn.maxScroll,drawn.gridY or 0))
        Win.Scroll(offset-drawn.scroll); wait(API.SETTLE)
        local positions = Org.Order().min or {}
        record("organizador_desenho", size, "organize_drawing_cursor", dragIconShown == true and cursorEmpty and nativeCursor() == nil,
            "o ícone do arrasto não apareceu ou o cursor do jogo ficou ocupado")
        record("organizador_desenho", size, "organize_drawing", positions[1] == 0 and positions[17] == ids[#ids], "desenho sem vazio na origem ou sem item no destino")
        measure("organizador_desenho", size, drawn.root, nil, nil, drawn.window, {organizador=offset})
        shot("organizador_desenho", size, drawn.frame, {organizador=offset})
        Win.Scroll(-1e6)
        Org.ResetOrder("min")
        Org.MakePlan("warband","organize")
        -- 0.34.1: a grade da categoria é uma aba do banco: 14 colunas de 7 (98 espaços), com os espaços vazios desenhados.
        Win.SetCategoryForTest("alq"); wait(API.SETTLE)
        local wg = Win.Surface()
        local grid = wg.grid or {}
        local cells, empty = 0, 0
        for _, b in pairs(wg.objs.gcell or {}) do if wg.used[b] then cells = cells + 1; if b.empty then empty = empty + 1 end end end
        checkTheme("organizador_grade", size, wg.theme)
        record("organizador_grade", size, "organize_grid98", grid.total == 98 and grid.cols == 14 and grid.rows == 7 and cells == 7 * (grid.fitCols or 0) and empty > 0
            and (Win.Text("cat.gcount") or ""):find("de 98 espaços", 1, true) ~= nil,
            string.format("grade %s×%s de %s, %d células à vista, %d vazias", tostring(grid.cols), tostring(grid.rows), tostring(grid.total), cells, empty))
        measure("organizador_grade", size, wg.root, nil, nil, wg.window)
        shot("organizador_grade", size, wg.frame)
        frostShots("organizador", size, wg.root, wg.frame, wg.window)
        Org.SetCarryMode("lista")
        Win.Open("exec"); wait(API.SETTLE)
        local wt = Win.Surface()
        checkTheme("organizador_transporte", size, wt.theme)
        record("organizador_transporte", size, "organize_carry_list", (Win.Text("exec.tr1") or ""):find("guilda", 1, true) ~= nil,
            "lista do transporte ausente: " .. tostring(Win.Text("exec.tr1")))
        measure("organizador_transporte", size, wt.root, nil, nil, wt.window)
        shot("organizador_transporte", size, wt.frame)
        Org.SetCarryMode("bolsas")
        local bankPlan = Org.Plan()
        for step, name in ipairs({"pegar", "ir", "guardar"}) do
            if step == 2 then sample.carry = {{item = "2770", count = 2}}; Org.ClearPlan() end
            if step == 3 then sample.kind = "guild" end
            Win.Open("exec"); wait(API.SETTLE)
            local ws = Win.Surface()
            local offset=math.max(0,math.min(ws.maxScroll,ws.transportY or 0))
            Win.Scroll(offset-ws.scroll); wait(API.SETTLE)
            local id = "organizador_" .. name
            local button = ws.objs.pill[step == 1 and "exec.trgo" or "exec.deposit"]
            record(id, size, "organize_trip", Win.Text("exec.stage"..step) ~= nil and
                ((step == 2 and Win.Text("exec.trbags") ~= nil) or (step ~= 2 and button and ws.used[button] == true)), "etapa ausente")
            measure(id, size, ws.root, nil, nil, ws.window, {organizador=offset})
            shot(id, size, ws.frame, {organizador=offset})
        end
        sample.kind, sample.carry = "warband", nil
        if bankPlan then Org.SetPlanForTest(bankPlan, bankPlan.scope) end
        Win.Scroll(-1e6)
        Win.Toggle(false)
    end
    -- O plano simulado termina conferido (nada é executado no banco real: Executar recusa a amostra).
    local plan = Org.Plan()
    local state = plan and addon.BankOrganizer.CopyState(plan.scope)
    if state then for _, step in ipairs(plan.steps) do addon.BankOrganizer.Apply(state, step, plan.scope) end end
    record("itens_conta_organizar", nil, "organize_verify", state ~= nil and #addon.BankOrganizer.Verify(plan, state) == 0, "o plano não chega ao alvo")
    record("itens_conta_organizar", nil, "organize_stack_merges",
        state ~= nil and addon.BankOrganizer.IncompletePairs(plan.scope,state)==0,
        "a amostra terminou com duas pilhas incompletas do mesmo item na mesma aba")
    local refused, why = Org.Run()
    record("itens_conta_organizar", nil, "organize_sample_refused", refused == nil and why == "sample", "a amostra não pode ser executada")
    -- 0.31.0: categorias exclusivas. Na amostra: 11 pilhas já numa aba que aceita ficam, a pedra sem categoria vai para as
    -- sobras (Diversos) e o minério espera a guilda. As contas vão sempre no detalhe (sem nomes de jogadores).
    local counts = plan and plan.counts or {}
    result({ scene = "itens_conta_organizar", check = "organize_counts", passed = counts.kept == 11 and counts.leftovers == 1 and counts.guild == 1,
        detail = string.format("ficam por já estar numa aba que aceita: %s; sobras: %s; esperam a guilda: %s", tostring(counts.kept),
            tostring(counts.leftovers), tostring(counts.guild)) })
    -- Tabela de coleta: GetLootSourceInfo fica fora da documentação gerada da 12.1.7; sem ela, nada é aprendido no saque.
    local _, hasApi = Org.GatherApi()
    if hasApi then result({ scene = "itens_conta_organizar", check = "organize_gather_api", passed = true })
    else run.writer.Skip({ scene = "itens_conta_organizar", check = "organize_gather_api", detail = "GetLootSourceInfo indisponível: a tabela de coleta só tem a semente" }) end
    -- 0.32.0: a janela do banco da guilda mostra os itens depois das leituras do NerdWow (sentinela guild_window, gravado na
    -- primeira abertura real da guilda e depois da leitura guiada do Organizar). O autoteste não abre o banco: lê a prova.
    -- 0.58.0: só vale a prova desta versão. A 0.57.1 reprovou por uma prova gravada na 0.56.3 (antes da conferência no mesmo
    -- instante): a prova de outra versão vira anotação, com o resultado dela à vista, até a próxima abertura real.
    local window = addon.SentinelAPI and addon.SentinelAPI.Case and addon.SentinelAPI.Case("guild_window")
    if not window then
        run.writer.Skip({ scene = "itens_conta_organizar", check = "guild_window", detail = "aguarda a primeira abertura real do banco da guilda" })
    elseif window.version ~= addon.Wow.Version() then
        run.writer.Skip({ scene = "itens_conta_organizar", check = "guild_window", detail = string.format(
            "aguarda uma abertura real do banco da guilda nesta versão (a última prova é da %s: %s; %s)", tostring(window.version),
            window.status == "passed" and "aprovada" or "reprovada", tostring(type(window.evidence) == "table" and window.evidence[1])) })
    else
        record("itens_conta_organizar", nil, "guild_window", window.status == "passed",
            "janela da guilda vazia depois de uma leitura do NerdWow: " .. tostring(type(window.evidence) == "table" and window.evidence[1]))
    end
    -- 0.29.0: prova da ausência de taint do nome e do ícone nas abas, pela primeira aplicação real (sentinela org_tablook).
    -- O autoteste não aplica nas abas reais do jogador: lê a prova. Sem aplicação ainda: anotado, sem reprovar.
    local proof = addon.SentinelAPI and addon.SentinelAPI.Case and addon.SentinelAPI.Case("org_tablook")
    if not proof then
        run.writer.Skip({ scene = "itens_conta_organizar", check = "tablook_proof",
            detail = Org.TabLookAvailable() and "aguarda a primeira aplicação real (Aplicar nas abas)" or ("opção bloqueada: " .. tostring(Org.TabLookReason())) })
    else
        record("itens_conta_organizar", nil, "tablook_proof", proof.status == "passed" and Org.TabLookAvailable(),
            "aplicação real bloqueada: " .. tostring(Org.TabLookReason()))
    end
    addon.BankOrganizerWindow.Toggle(false)
    Org.UseSampleForTest(nil)
    Inv.UseStoreForTest(nil)
end

local function attemptAll(list)
    for _, step in ipairs(list) do if type(step[1]) == "function" then pcall(unpack(step)) end end
end

-- 0.55.0 (Roadmap 3.12): janelas redimensionáveis e estado lembrado, com os dados fictícios de cada janela. Por janela e
-- tamanho de texto: o mínimo e o máximo passam pelas mesmas verificações de corte e sobreposição (measure) e o texto fica do
-- mesmo tamanho; reabrir (depois de esquecer o que estava em memória, como num /reload) volta à mesma posição, tamanho e
-- aba; um estado gravado fora da tela volta para dentro. As alças são as mesmas do jogador (ResizeBegin/Move/End).
local function windowsScene()
    local deps = run.deps
    local profiles = deps.Profiles
    if not profiles or not addon.Window.profiles then
        run.writer.Skip({ scene = "janelas", check = "resize", detail = "perfis indisponíveis" }); return
    end
    local F = addon.SelfTestFixtures
    local list = {
        { id = "qlog", name = "missoes", UI = addon.QuestWindow, fixture = F.AccountQuests, needs = "C_QuestLog" },
        { id = "mounts", name = "colecoes", UI = addon.CollectionsUI, fixture = F.AccountCollections, needs = "C_MountJournal",
            tab = function(UI) UI.SetTab(2) end },
        { id = "economy", name = "economia", UI = addon.EconomyUI, fixture = F.Economy, needs = "C_CurrencyInfo",
            tab = function(UI) UI.SetTab(2) end },
        { id = "accountItems", name = "bolsas", UI = addon.BagsWindowUI, fixture = F.Bags, bags = true },
    }
    local function inside(frame)
        local screen = rectOf(UIParent)
        local r = rectOf(frame)
        if not screen or not r then return false, "sem retângulo" end
        local ok = r.left >= -1 and r.bottom >= -1 and r.left + r.width <= screen.width + 1 and r.bottom + r.height <= screen.height + 1
        return ok, string.format("%.0f,%.0f %.0f×%.0f na tela %.0f×%.0f", r.left, r.bottom, r.width, r.height, screen.width, screen.height)
    end
    local function same(a, b) return a and b and math.abs(a.left - b.left) < 1 and math.abs(a.bottom - b.bottom) < 1
        and math.abs(a.width - b.width) < 1 and math.abs(a.height - b.height) < 1 end
    for _, entry in ipairs(list) do
        local UI = entry.UI
        if UI and UI.Toggle and (not entry.needs or global(entry.needs)) then
            run.economyOpened = not entry.bags and UI or run.economyOpened
            run.bagsOpened = entry.bags and UI or run.bagsOpened
            local data = entry.fixture()
            -- 0.55.1: as casas de janelas_bolsas com os mesmos ícones conferidos das cenas bolsas_* (antes, sem conferência,
            -- um caminho que não existe deixava a casa sem ícone: "Espaço de bolsa sem ícone" no mínimo e no máximo).
            if entry.bags then fixtureIcons(data.info, "janelas_bolsas") end
            UI.UseFixture(data)
            for _, size in ipairs(addon.SelfTest.TEXT_SIZES) do
                local theme = useTheme()
                deps.Settings.Apply({ textSize = size, themeAuto = false, theme = theme })
                profiles.SetPieces({})
                UI.Toggle(false); wait(API.SETTLE)
                local opened = entry.bags and UI.Toggle(true, "bags") or (not entry.bags and UI.Toggle(true))
                wait(API.SETTLE)
                local s = UI.Surface()
                local parts = s.window
                local scene = "janelas_" .. entry.name
                result({ scene = scene, textSize = size, check = "resizable", passed = opened == true and parts and parts.resizable == true and parts.resize ~= nil })
                if opened and parts and parts.resize then
                    local title = addon.FontAPI.Physical(parts.title)
                    -- 0.56.2: o mínimo e o máximo partem do tamanho padrão (camada limpa acima), nunca do tamanho do jogador.
                    local expected, placed, kx, ky = defaultPixelRect(entry.id)
                    local start = pixelRect(s.frame)
                    result({ scene = scene, textSize = size, check = "default_size", passed = expected ~= nil and rectDistance(start, expected) <= DEFAULT_RECT_TOLERANCE,
                        detail = "aberta " .. rectText(start) .. ", padrão " .. rectText(expected) })
                    for _, extreme in ipairs({ { "minimo", -1 }, { "maximo", 1 } }) do
                        local r = parts.resize
                        local began = r.Begin({ B = true, R = true })
                        if began then r.Move(extreme[2] * 6000, extreme[2] * 6000) end
                        local ended = began and r.End(false)
                        wait(API.SETTLE)
                        s = UI.Surface(); parts = s.window
                        local name = scene .. "_" .. extreme[1]
                        result({ scene = name, textSize = size, check = "resize_saved", passed = ended == true })
                        local limits = placed and placed.limits
                        if limits then
                            local k = placed.scale
                            local wantW = (extreme[2] < 0 and limits.minWidth or limits.maxWidth) * k * kx
                            local wantH = (extreme[2] < 0 and limits.minHeight or limits.maxHeight) * k * ky
                            local got = pixelRect(s.frame)
                            local fits = got ~= nil and math.abs(got.width - wantW) <= DEFAULT_RECT_TOLERANCE and math.abs(got.height - wantH) <= DEFAULT_RECT_TOLERANCE
                            result({ scene = name, textSize = size, check = "resize_limits_default", passed = fits,
                                detail = string.format("%s; esperado %.0f×%.0f pelo padrão", rectText(got), wantW, wantH) })
                        else
                            result({ scene = name, textSize = size, check = "resize_limits_default", passed = false, detail = "sem limites do padrão" })
                        end
                        local ok, why = inside(s.frame)
                        result({ scene = name, textSize = size, check = "resize_on_screen", passed = ok, detail = why })
                        local now = addon.FontAPI.Physical(parts.title)
                        result({ scene = name, textSize = size, check = "resize_text_size", passed = title ~= nil and now ~= nil and math.abs(title - now) < .01,
                            detail = string.format("%.2f px antes, %.2f px depois", title or -1, now or -1) })
                        measure(name, size, s.root, nil, nil, s.window)
                        shot(name, size, s.frame)
                    end
                    -- Reabrir: mesma posição, tamanho e aba.
                    if entry.tab then entry.tab(UI); wait(API.SETTLE) end
                    if entry.bags then UI.Toggle(true, "items"); wait(API.SETTLE) end
                    s = UI.Surface()
                    local before, tab = rectOf(s.frame), s.tab
                    UI.Toggle(false); wait(API.SETTLE)
                    addon.Window.ForgetRecall(entry.id)
                    UI.Toggle(true)
                    wait(API.SETTLE)
                    s = UI.Surface()
                    result({ scene = scene, textSize = size, check = "reopen_same", passed = same(before, rectOf(s.frame)) and s.tab == tab,
                        detail = string.format("aba %s antes, %s depois", tostring(tab), tostring(s.tab)) })
                    -- Estado gravado fora da tela (outro monitor, outra resolução): volta para dentro.
                    profiles.SetPieces({ [entry.id] = { x = -900, y = 400, w = 900, h = 400 } })
                    wait(API.SETTLE)
                    s = UI.Surface()
                    local ok, why = inside(s.frame)
                    result({ scene = scene, textSize = size, check = "offscreen_back", passed = ok, detail = why })
                end
                UI.Toggle(false)
            end
            UI.UseFixture(nil)
            if entry.bags then run.bagsOpened = nil else run.economyOpened = nil end
        end
    end
    profiles.SetPieces({})
end
-- Desfazer de cada tipo de cena depois de um erro interno: só o que aquela cena abre e fecharia no próprio fim.
local undo = {}
undo.performance = function() if run.perfCleanup then run.perfCleanup() end end
undo.view = function()
    pcall(run.deps.Effects.Leave, true)
    if run.ownsNativeBags then pcall(NerdWowSelfTestCloseNativeBags) end
end
undo.bags = function()
    local UI = addon.BagsWindowUI
    attemptAll({ { UI.SimulateCombatForTest, false }, { UI.Toggle, false }, { UI.UseFixture, nil } })
    run.bagsOpened = nil
end
undo.windows = function()
    for _, UI in ipairs({ addon.QuestWindow, addon.CollectionsUI, addon.EconomyUI, addon.BagsWindowUI }) do
        attemptAll({ { UI.Toggle, false }, { UI.UseFixture, nil } })
    end
    run.economyOpened, run.bagsOpened = nil, nil
end
undo.book = function()
    attemptAll({ { addon.ConfigurationUI.Close }, { addon.ConfigurationUI.SetSampleProfileForTest, nil } })
end
undo.edit = function()
    pcall(addon.EditMode.SetCursorSource, nil)
    if addon.EditMode.IsOpen() then pcall(addon.EditMode.Close) end
end
undo.corners = function()
    local C = addon.CornersUI
    attemptAll({ { C.CloseList, false }, { C.SetMenuFixtureForTest, nil }, { C.Query, "" }, { C.ToggleAbout, false }, { C.SetLfgForTest, nil } })
end
undo.notify = function()
    local Nn = addon.NotificationsUI
    attemptAll({ { Nn.SetObstaclesForTest, nil }, { Nn.UseFixtureForTest, false }, { Nn.Layout } })
end
undo.minimap = function()
    local Mm = addon.MinimapFrameUI
    attemptAll({ { Mm.SetShotFixture, false }, { Mm.SetMailForTest, nil }, { Mm.SetCoordsForTest, nil }, { Mm.Apply } })
end
undo.account = function()
    local UI = run.economyOpened
    run.economyOpened = nil
    if UI then pcall(UI.Toggle, false); pcall(UI.UseFixture, nil) end
    attemptAll({ { addon.CornersUI.CloseList, false }, { addon.CornersUI.Query, "" } })
end
undo.organize = function()
    attemptAll({ { addon.BankOrganizerWindow.Toggle, false }, { addon.BankOrganizerAPI.UseSampleForTest, nil },
        { addon.AccountInventoryAPI.UseStoreForTest, nil } })
end
-- Fim de cada cena: devolve o que ela possa ter deixado (print, conversa, configurações e posições das peças).
-- Depois de um erro interno, também roda o desfazer do tipo da cena.
local function resetScene(baseline, revert)
    local deps = run.deps
    run.closing = true
    releaseIsolation(run)
    pcall(restorePrivacy, run, "geral")
    if run.controller then pcall(run.controller.Close); run.controller = nil end
    if revert then pcall(revert) end
    for key, value in pairs(baseline.settings) do
        pcall(function() if not same(deps.Settings.Read(key), value) then deps.Settings.Set(key, value) end end)
    end
    if baseline.pieces and deps.Profiles and not same(deps.Profiles.Pieces(), baseline.pieces) then
        pcall(deps.Profiles.SetPieces, baseline.pieces)
    end
    run.closing = false
    run.variant = nil; run.theme = nil
end
-- Cada cena roda numa corrotina própria dentro da do autoteste: wait() suspende as duas e API.Resume retoma a da
-- cena. Um erro interno vira o resultado internal_error da cena, com diagnóstico; a cena é desfeita e a seguinte roda.
local function runScene(id, kind, fn, ...)
    local baseline = { settings = run.deps.Settings.Get(), pieces = run.deps.Profiles and run.deps.Profiles.Pieces() or nil }
    if kind=="organize" or kind=="notify" or kind=="status" or kind=="corners" or kind=="minimap" then run.sceneUndo=undo[kind] end
    local co = coroutine.create(fn)
    local ok, fault = coroutine.resume(co, ...)
    while ok and coroutine.status(co) ~= "dead" do
        coroutine.yield()
        ok, fault = coroutine.resume(co)
    end
    -- Interrompido no meio da cena (jogador, combate): finish já devolveu tudo e encerrou o relatório.
    if not run or run.done then return end
    if not ok then
        if kind=="chat" then addon.ChatUI.UseFixture(nil) end
        addon.DiagnosticAPI.Record("interface", "self_test_failed", addon.DiagnosticAPI.Capture(fault), { stage = "self_test", scene = id })
        result({ scene = id, check = "internal_error", passed = false, detail = type(fault) == "string" and fault or "erro interno" })
    end
    resetScene(baseline, not ok and undo[kind] or nil)
    run.sceneUndo=nil
end

-- 0.59.2: escala de referência antes das cenas. Guarda a do jogador (CVars useUiScale e uiScale e a Escala da
-- interface do NerdWow), aplica useUiScale 1, uiScale 0,64 e Escala 100% e espera o UIParent chegar à escala. Sem
-- conseguir, avisa, segue e grava a escala real: o comparador marca esses prints "escala diferente" em vez de comparar.
local function referenceScale()
    local S = addon.SelfTest
    local store, settings = run.deps.Store, run.deps.Settings
    local target = tonumber(S.REFERENCE_UI_SCALE)
    local original = { useUiScale = readCVar("useUiScale"), uiScale = readCVar("uiScale"), interfaceScale = settings.Read("interfaceScale") }
    local held = store.HeldUiScale and store.HeldUiScale()
    local outcome
    if held then
        -- Guarda de uma queda anterior: o original verdadeiro é o guardado.
        original = held
    elseif not (store.HoldUiScale and store.HoldUiScale(original)) then
        outcome = "refused:hold"
    end
    if not outcome then
        run.scaleHeld, run.scaleOriginal = true, store.HeldUiScale()
        if addon.ConversationPlatform.InCombat() then outcome = "refused:combat"
        else
            local ok = writeCVar("useUiScale", "1")
            ok = writeCVar("uiScale", S.REFERENCE_UI_SCALE) and ok
            if settings.Read("interfaceScale") ~= S.REFERENCE_INTERFACE_SCALE then settings.Set("interfaceScale", S.REFERENCE_INTERFACE_SCALE) end
            if not ok then outcome = "refused:cvar"
            elseif settings.Read("interfaceScale") ~= S.REFERENCE_INTERFACE_SCALE then outcome = "refused:interface" end
        end
    end
    -- O jogo aplica a escala no UIParent e avisa as janelas (UI_SCALE_CHANGED); até 3 s.
    local waited = 0
    while not outcome and math.abs((effectiveScale() or 0) - target) >= .0005 and waited < 3 do wait(.1); waited = waited + .1 end
    local scale = effectiveScale()
    if not outcome then
        outcome = math.abs((scale or 0) - target) < .0005 and ((original.useUiScale == "1" and math.abs(tonumber(original.uiScale) - target) < .0005
            and original.interfaceScale == S.REFERENCE_INTERFACE_SCALE) and "same" or "applied")
            or "refused:scale"
    end
    if not outcome:find("^refused") then wait(API.SETTLE) end
    -- O canto direito sobe acima da barra de micro menu e bolsas da Blizzard, e a altura padrão das janelas da conta vai
    -- até o canto direito: o topo dessa barra (Modo de Edição do jogador) fica registrado para explicar uma diferença.
    local bar, barTop = global("MicroButtonAndBagsBar"), nil
    if call(bar, "IsShown") == true then
        local top, k, parentK = call(bar, "GetTop"), call(bar, "GetEffectiveScale"), call(UIParent, "GetEffectiveScale")
        if type(top) == "number" and type(k) == "number" and type(parentK) == "number" and parentK > 0 then
            barTop = top * k / parentK
        end
    end
    run.scaleOutcome = outcome
    run.writer.ShotScale(scale, outcome, barTop, settings.Read("interfaceScale"))
    result({ scene = "geral", check = "ui_scale_reference", passed = not outcome:find("^refused"),
        detail = string.format("referência uiScale %s e Escala da interface " .. S.REFERENCE_INTERFACE_SCALE .. "%%; em vigor %s e " .. tostring(settings.Read("interfaceScale")) .. "%% (%s); jogador useUiScale %s, uiScale %s, Escala da interface %s%%; barra de micro menu e bolsas: topo %s",
            S.REFERENCE_UI_SCALE, tostring(scale), outcome, tostring(original.useUiScale), tostring(original.uiScale), tostring(original.interfaceScale),
            barTop and string.format("%.1f", barTop) or "escondida") })
    if outcome:find("^refused") then
        addon.Wow.Print(string.format("NerdWow autoteste: a escala de referência (uiScale %s) não pôde ser aplicada (%s). Os prints saem com a escala %s e o comparador os marca \"escala diferente\".",
            S.REFERENCE_UI_SCALE, outcome, tostring(scale)))
    end
end
-- GetAlpha devolve o valor pedido ou um dos dois passos físicos adjacentes.
function API.FadeAlpha(object,expected)
    local value = call(object,"GetAlpha")
    if type(value) ~= "number" then return false end
    local scaled = expected * 255
    if value == expected then return true end
    local step = value * 255
    local nearest = math.floor(step + .5)
    return math.abs(step-nearest) < .00001 and (nearest == math.floor(scaled) or nearest == math.ceil(scaled))
end

-- O suporte esmaece pelo alfa dos quadros de arte: o jogo ignora SetAlpha em textura com degradê. Nenhum desenho pode
-- ficar fora deles, e o alfa próprio de cada região não muda.
function API.FadeArtwork(block)
    local initial = {}
    local pet = block.pet
    local groups = {{block.root,block.art,"suporte"}}
    if pet then
        groups[2] = {pet.tab,pet.art,"aba de mascote"}
        groups[3] = {pet.lid,pet.lidArt,"tampa"}
    end
    for name,shape in pairs(block.stance and block.stance.shapes or {}) do
        groups[#groups+1] = {shape.host,shape.art,"contorno das posturas "..name}
    end
    for _,group in ipairs(groups) do
        local host,art,name = group[1],group[2],group[3]
        if #list(host,"GetRegions") > 0 then return nil,name.." com desenho fora do quadro de arte" end
        local regions = {}
        for index,region in ipairs(list(art,"GetRegions")) do
            local base = call(region,"GetAlpha")
            if type(base) ~= "number" then return nil,"alfa inicial de "..name..", região "..index end
            regions[index] = {region=region,base=base}
        end
        if #regions == 0 then return nil,name.." sem regiões" end
        initial[#initial+1] = {frame=art,name=name,regions=regions}
    end
    initial[#initial+1] = {frame=block.sign,name="número da página",regions={}}
    return initial
end

function API.CheckFadeArtwork(initial,factor)
    if not initial then return false end
    for _,item in ipairs(initial) do
        if not API.FadeAlpha(item.frame,factor) then
            return false,item.name.." • esperado "..factor.." • observado "..tostring(call(item.frame,"GetAlpha"))
        end
        for index,part in ipairs(item.regions) do
            if not API.FadeAlpha(part.region,part.base) then
                return false,item.name..", região "..index.." • esperado "..part.base.." • observado "..tostring(call(part.region,"GetAlpha"))
            end
        end
    end
    return true
end

function API.ActionStates(buttons)
    if not buttons[3].glow:IsShown() or not buttons[6].glow:IsShown() or not buttons[12].grid:IsShown() then
        return false,"brilho ou grade"
    end
    local missing=false
    for _,item in ipairs({{buttons[7].count,"2"},{buttons[8].count,"18"},{buttons[9].seconds,"7"}}) do
        local ok,value=pcall(item[1].GetText,item[1])
        if not ok or (issecretvalue and issecretvalue(value)) then
            missing=true
        elseif value~=item[2] then
            return false,"contagem ou recarga divergente"
        end
    end
    if missing then return nil,"texto de contagem ou recarga indisponível" end
    return true
end

function API.ActionRowsCheck(rows)
    local a,b,c=rows[1],rows[2],rows[3]
    local first,second,third=a.buttons[1],b.buttons[1],c.buttons[1]
    local w1,w2,w3=call(first.frame,"GetWidth"),call(second.frame,"GetWidth"),call(third.frame,"GetWidth")
    if not (w1 and w2 and w3 and w1<w2 and w2<w3) then return false,"escala das linhas" end
    local ok,key1=pcall(first.key.GetText,first.key)
    local key2=call(second.key,"GetText")
    if not ok or (issecretvalue and issecretvalue(key1)) or (key1 and key1~="") or not key2 or key2=="" then
        return false,"atalhos das linhas 1 e 2"
    end
    if b.buttons[12].grid:IsShown() or not a.buttons[12].grid:IsShown() then return false,"grade das linhas 1 e 2" end
    if not first.icon:IsVisible() or not second.icon:IsVisible() then return false,"ícones das linhas 1 e 2" end
    for n,row in ipairs(rows) do
        for i=2,12 do
            local left=call(row.buttons[i].frame,"GetLeft")
            local right=call(row.buttons[i-1].frame,"GetRight")
            if not left or not right or left<right-.5 then return false,"posição da linha "..n..", botão "..i end
        end
    end
    return true
end

-- Barra de mascote: amostra do mockup, sem depender do mascote do jogador. Um print por tamanho de texto.
local petCapture
local function petScenes(settings)
    local ui,scene=addon.PetBarUI,"acoes_mascote"
    local bars=addon.ActionBarsUI
    if not ui or not addon.NativePet then return end
    settings.Set("petBar","on")
    local pet=ui.Surface()
    result({scene=scene,check="opened",passed=pet~=nil})
    if not pet then return end
    local issues={}
    addon.NativePet.Audit(function() end,issues)
    result({scene=scene,check="replaced_off",passed=addon.NativePet.Active() and #issues==0,detail=table.concat(issues,", ")})
    local wrong={}
    for i,b in ipairs(pet.row.buttons) do
        if b.frame:GetAttribute("type")~="pet" or b.frame:GetAttribute("action")~=i then wrong[#wrong+1]="espaço "..i end
        for _,key in ipairs({GetBindingKey(b.command)}) do
            if GetBindingAction(key,true)~="CLICK "..b.frame:GetName()..":Key" then wrong[#wrong+1]=b.command end
        end
    end
    result({scene=scene,check="bindings",passed=#wrong==0,detail=table.concat(wrong,", ")})
    local clean,detail=bars.SecureFields()
    result({scene=scene,check="secure_fields",passed=clean,detail=detail})
    if not clean then run.actionAudit={ok=false,detail=detail} end
    if not petCapture then petCapture=CreateFrame("Frame",nil,UIParent); petCapture:EnableMouse(false) end
    local data=addon.SelfTestFixtures.Pet()
    for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
        settings.Apply({textSize=size,themeAuto=false,theme=useTheme()})
        ui.UseFixture({none=true})
        wait(API.SETTLE)
        local function check(name,ok,why) result({scene=scene,textSize=size,check=name,passed=ok==true,detail=why}) end
        check("pet_absent",not pet.tab:IsVisible() and pet.lid:IsVisible())
        ui.UseFixture(data)
        bars.UseFixture(addon.SelfTestFixtures.Actions(),1)
        wait(API.SETTLE)
        local root=bars.Surface().root
        check("pet_present",pet.tab:IsVisible() and not pet.lid:IsVisible())
        local inside=pet.tab:GetLeft()>root:GetLeft() and pet.tab:GetRight()<root:GetRight() and pet.tab:GetTop()>root:GetTop()
        check("pet_tab",inside)
        local floor,shown=true,0
        for i,b in ipairs(pet.row.buttons) do
            if b.icon:IsVisible() then shown=shown+1 end
            local _,font=b.key:GetFont()
            if font<addon.FontAPI.Scale(size).minimum-.05 or b.key:GetStringWidth()>b.frame:GetWidth() then floor=false end
            if (b.auto:IsVisible() and true or false)~=(data[i].auto==true) then floor=false end
        end
        check("pet_slots",floor and shown==9)
        petCapture:ClearAllPoints()
        petCapture:SetPoint("BOTTOMLEFT",root,"BOTTOMLEFT")
        petCapture:SetPoint("BOTTOMRIGHT",root,"BOTTOMRIGHT")
        petCapture:SetPoint("TOP",pet.tab,"TOP")
        petCapture:Show()
        shot(scene,size,petCapture)
        petCapture:Hide()
    end
    ui.UseFixture(nil)
    settings.Set("petBar","off")
end
-- Barra de posturas: as duas composições do mockup, sem depender da classe. Três posturas sem mascote e seis com ele.
local function stanceScenes(settings)
    local ui,bars,native=addon.StanceBarUI,addon.ActionBarsUI,addon.NativeStance
    if not ui or not native then return end
    settings.Apply({stanceBar="on",petBar="on"})
    local scene,issues="acoes_posturas",{}
    native.Audit(function() end,issues)
    result({scene=scene,check="replaced_off",passed=native.Active() and #issues==0,detail=table.concat(issues,", ")})
    local state,wrong=ui.State(),{}
    for i,b in ipairs(state.view and state.view.row.buttons or {}) do
        if b.frame:GetAttribute("type")~="spell" then wrong[#wrong+1]="espaço "..i end
        -- As teclas ficam no comando do jogo: nenhuma substituição do NerdWow.
        for _,key in ipairs({GetBindingKey(b.command)}) do
            if GetBindingAction(key,true)~=b.command then wrong[#wrong+1]=b.command end
        end
    end
    result({scene=scene,check="bindings",passed=state.view~=nil and #wrong==0,detail=table.concat(wrong,", ")})
    local clean,detail=bars.SecureFields()
    result({scene=scene,check="secure_fields",passed=clean,detail=detail})
    if not clean then run.actionAudit={ok=false,detail=detail} end
    if not state.view then return end
    if not petCapture then petCapture=CreateFrame("Frame",nil,UIParent); petCapture:EnableMouse(false) end
    for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
        settings.Apply({textSize=size,themeAuto=false,theme=useTheme()})
        for _,item in ipairs({{"acoes_posturas",3,false},{"acoes_posturas_mascote",6,true}}) do
            local id,count,pet=unpack(item)
            ui.UseFixture(addon.SelfTestFixtures.Stances(count,pet))
            addon.PetBarUI.UseFixture(pet and addon.SelfTestFixtures.Pet() or {none=true})
            bars.UseFixture(addon.SelfTestFixtures.Actions(),1)
            wait(API.SETTLE)
            local function check(name,ok,why) result({scene=id,textSize=size,check=name,passed=ok==true,detail=why}) end
            local surface=bars.Surface()
            local own,mascot,root=surface.stance,surface.pet,surface.root
            check("stance_present",own~=nil and own.tab:IsVisible() and own.count==count)
            if own then
                local art={}
                for name,shape in pairs(own.shapes) do if shape.host:IsVisible() then art[#art+1]=name end end
                check("stance_outline",#art==1 and art[1]==(pet and "both" or "solo"),table.concat(art,", "))
                local floor,shown=true,0
                for i,b in ipairs(own.row.buttons) do
                    if b.frame:IsVisible() then shown=shown+1 end
                    local _,font=b.key:GetFont()
                    if i<=count and (font<addon.FontAPI.Scale(size).minimum-.05 or b.key:GetStringWidth()>b.frame:GetWidth()) then floor=false end
                end
                check("stance_slots",floor and shown==count,shown.." de "..count)
                local left,top,right=own.tab:GetLeft(),own.tab:GetTop(),own.tab:GetRight()
                local apart=not pet or right<=mascot.tab:GetLeft()+.5 and math.abs(mascot.tab:GetTop()-top)<1
                check("stance_tab",math.abs(left-root:GetLeft())<1 and top>root:GetTop() and apart)
                petCapture:ClearAllPoints()
                petCapture:SetPoint("BOTTOMLEFT",root,"BOTTOMLEFT")
                petCapture:SetPoint("BOTTOMRIGHT",root,"BOTTOMRIGHT")
                petCapture:SetPoint("TOP",own.tab,"TOP")
                petCapture:Show()
                shot(id,size,petCapture)
                petCapture:Hide()
            end
        end
    end
    ui.UseFixture(nil)
    addon.PetBarUI.UseFixture(nil)
    settings.Apply({stanceBar="off",petBar="off"})
end
local function actionScenes(settings,samples)
    local ui=addon.ActionBarsUI
    settings.Set("actionBarsEnabled",true)
    local s=ui and ui.Surface()
    if not s then
        result({scene="bloco_central",check="opened",passed=false,detail="Barras de ação indisponíveis"})
        return
    end
    local data=addon.SelfTestFixtures.Actions()
    local native,issues=addon.NativeActions,{}
    local roots=0
    native.Audit(function() roots=roots+1 end,issues)
    result({scene="bloco_central",check="replaced_off",passed=roots==3 and #issues==0,detail=table.concat(issues,", ")})
    local keys,wrong=0,{}
    for _,row in ipairs(s.rows) do
        for _,b in ipairs(row.buttons) do
            for _,key in ipairs({GetBindingKey(b.command)}) do
                keys=keys+1
                if GetBindingAction(key,true)~="CLICK "..b.frame:GetName()..":LeftButton" or b.frame:GetAttribute("type")~="action" then
                    wrong[#wrong+1]=b.command
                end
            end
        end
    end
    result({scene="bloco_central",check="bindings",passed=keys>0 and #wrong==0,detail=keys.." teclas. "..table.concat(wrong,", ")})
    result({scene="bloco_central",check="pagination",passed=ui.CheckPage()})
    local clean,detail=ui.SecureFields()
    run.actionAudit={ok=clean,detail=detail}
    result({scene="bloco_central",check="secure_fields",passed=clean,detail=detail})
    run.writer.Skip({scene="bloco_central",check="hardware_click",
        detail="Fora de combate e com cursor vazio, clique num espaço vazio e aperte a tecla dele. Confira /nerdwow diagnostico e taint.log."})
    settings.Set("actionBarsEnabled",false)
    local back=ui.Off()
    for _,row in ipairs(s.rows) do
        for _,b in ipairs(row.buttons) do
            for _,key in ipairs({GetBindingKey(b.command)}) do
                if GetBindingAction(key,true)~=b.command then back=false end
            end
        end
    end
    result({scene="bloco_central",check="native_restored",passed=back})
    settings.Set("actionBarsEnabled",true)
    local restored,why=ui.SecureFields()
    result({scene="bloco_central",check="actions_reenabled",passed=restored and native.Active(),detail=why})
    if not restored then run.actionAudit={ok=false,detail=why} end
    addon.StatusBarsUI.UseFixture(samples[#samples-1])
    local defaults={actionRows="3"}
    for n=1,3 do
        local key="actionRow"..n
        defaults[key.."Scale"],defaults[key.."Gap"]=100,100
        defaults[key.."Keys"],defaults[key.."Empty"],defaults[key.."Fade"]=true,"game","follow"
    end
    settings.Apply(defaults)
    ui.UseFixture(data)
    local height=s.root:GetHeight()
    ui.TestCombat(true)
    settings.Set("actionRows","1")
    local deferred=ui.Surface().pending and s.root:GetHeight()==height and s.rows[3].frame:IsShown()
    ui.TestCombat(false)
    ui.Layout()
    result({scene="bloco_central",check="combat",passed=deferred and not s.rows[2].frame:IsShown() and s.root:GetHeight()<height})
    for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
        settings.Apply({textSize=size,themeAuto=false,theme=useTheme()})
        for _,item in ipairs({{"acoes_1",1,1},{"acoes_2",2,1},{"acoes_3",3,1},{"acoes_pagina_2",3,2},{"acoes_flyout",3,1}}) do
            local scene,count,page=unpack(item)
            settings.Set("actionRows",tostring(count))
            if scene=="acoes_flyout" then
                data[1].icon=data[2].icon
                data[2].flyout=true
                data[4].flyout,data[4].open=true,true
            end
            ui.UseFixture(data,page)
            wait(API.SETTLE)
            local function check(name,ok)
                result({scene=scene,textSize=size,check=name,passed=ok==true})
            end
            local rail=addon.StatusBarsUI.Surface().rail
            check("status_overlap",rail:IsVisible() and math.abs(s.root:GetBottom()-rail:GetTop())<1)
            local correct=true
            for n,row in ipairs(s.rows) do
                if (row.frame:IsVisible() and true or false)~=(n<=count) then correct=false end
                if n<=count then
                    for i,b in ipairs(row.buttons) do
                        if b.slot~=({(page-1)*12,60,48})[n]+i or b.frame:GetScript("OnUpdate") then correct=false end
                    end
                end
            end
            check("action_rows",correct)
            local b=s.rows[1].buttons
            if scene=="acoes_flyout" then
                check("flyout_arrow",not b[1].arrow:IsShown() and b[2].arrow:IsVisible()
                    and not b[2].arrowOpen and b[4].arrow:IsVisible() and b[4].arrowOpen
                    and b[2].arrow:GetWidth()*UIParent:GetEffectiveScale()>=13
                    and math.abs(b[2].arrow:GetTop()-b[2].frame:GetTop())<1)
                data=addon.SelfTestFixtures.Actions()
            end
            local states,why=API.ActionStates(b)
            local entry={scene=scene,textSize=size,check="action_states",passed=states,detail=why}
            if states==nil then run.writer.Skip(entry) else result(entry) end
            check("action_idle",not ui.Surface().ticking and not s.root:GetScript("OnUpdate"))
            shot(scene,size,s.root)
        end
        local adjusted={actionRows="3",actionRow1Scale=70,actionRow1Gap=0,actionRow2Scale=100,actionRow2Gap=150,
            actionRow3Scale=130,actionRow3Gap=300,actionRow1Keys=false,actionRow2Empty="hide",actionRow3Fade="pin"}
        settings.Apply(adjusted)
        ui.UseFixture(addon.SelfTestFixtures.Actions(),1)
        wait(API.SETTLE)
        local a,b,c=unpack(s.rows)
        local scene="acoes_ajustes_por_linha"
        local ok,why=API.ActionRowsCheck(s.rows)
        result({scene=scene,textSize=size,check="action_rows",passed=ok,detail=why})
        shot(scene,size,s.root)
        addon.CenterFade.Preview("all")
        scene="acoes_linha_fixa"
        result({scene=scene,textSize=size,check="fade_scope",passed=API.FadeAlpha(a.frame,.25)
            and API.FadeAlpha(b.frame,.25) and API.FadeAlpha(c.frame,1) and c.leather.c[1]:IsVisible()
            and API.FadeAlpha(s.page,1),detail="linhas 1 e 2 esmaecidas, linha 3 e página legíveis"})
        shot(scene,size,s.root)
        addon.CenterFade.Preview(nil)
        settings.Apply(defaults)
    end
    petScenes(settings)
    stanceScenes(settings)
    ui.UseFixture(nil)
end

function API.AuditUnit(native,writer,scene)
    local issues,unknown={},{}
    native.Audit(function() end,issues,unknown)
    for _,item in ipairs(unknown) do
        writer.Skip({scene=scene,check="native_unverifiable",detail=item})
    end
    return native.Active() and #issues==0,table.concat(issues,", ")
end

-- Janela do jogador (0.69.0). O resto da rodada corre com ela desligada, para as referências aprovadas continuarem valendo.
local function playerScenes(settings,bars)
    local ui,native=addon.PlayerFrameUI,addon.NativePlayer
    if ui then ui.TestVisible(true) end
    if not ui or not ui.Surface() then
        result({scene="janela_jogador",check="opened",passed=false,detail="Janela do jogador indisponível"})
        return
    end
    local passed,why=API.AuditUnit(native,run.writer,"janela_jogador")
    result({scene="janela_jogador",check="replaced_off",passed=passed,detail=why})
    local clean,detail=ui.SecureFields()
    if run.actionAudit and not clean then run.actionAudit={ok=false,detail=detail} end
    result({scene="janela_jogador",check="secure_fields",passed=clean,detail=detail})
    run.writer.Skip({scene="janela_jogador",check="hardware_click",
        detail="Clique na janela para selecionar o personagem e use o botão direito para abrir o menu, dentro e fora de combate."})
    addon.PlayerFrameUI.TestVisible(false)
    result({scene="janela_jogador",check="session_kept",passed=not ui.Surface() and native.Active()})
    addon.PlayerFrameUI.TestVisible(true)
    result({scene="janela_jogador",check="player_reenabled",passed=ui.Surface()~=nil and native.Active()})
    if not ui.Surface() then return end
    local samples,actions=addon.SelfTestFixtures.Player(),addon.SelfTestFixtures.Actions()
    ui.TestCombat(true)
    addon.PlayerFrameUI.TestVisible(false)
    local deferred=ui.Surface() and ui.Surface().pending and native.Active()
    ui.TestCombat(false)
    addon.PlayerFrameUI.TestVisible(true)
    ui.Layout()
    result({scene="janela_jogador",check="combat",passed=deferred==true and ui.Surface()~=nil and not ui.Surface().pending})
    for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
        settings.Apply({textSize=size,themeAuto=false,theme=useTheme()})
        for _,sample in ipairs(samples) do
            settings.Set("actionRows",tostring(sample.rows))
            bars.UseFixture(actions,1)
            ui.UseFixture(sample)
            wait(API.SETTLE)
            local s=ui.Surface()
            local function check(name,ok,why)
                result({scene=sample.id,textSize=size,check=name,passed=ok==true,detail=ok~=true and why or nil})
            end
            local own,block=rectOf(s.root),rectOf(bars.Surface().root)
            check("player_dock",own and block and own.left>=0 and own.left+own.width<=block.left+1
                and math.abs(own.bottom-block.bottom)<=1,"fora do lugar ao lado das barras")
            local cut={}
            local v=s.view
            for name,label in pairs({nome=v.name,classe=v.class,["nível"]=v.level,vida=v.health.value,["vida %"]=v.health.percent,
                recurso=v.power.value,["recurso %"]=v.power.percent}) do
                if call(label,"IsVisible")~=true or call(label,"IsTruncated")==true then cut[#cut+1]=name end
            end
            table.sort(cut)
            check("player_text",#cut==0,"cortado ou escondido: "..table.concat(cut,", "))
            local shown=0
            for i,pip in ipairs(v.pips) do if pip.off:IsShown() and API.FadeAlpha(pip.on,i<=sample.points and 1 or 0) then shown=shown+1 end end
            check("player_points",shown==(sample.max or 0),shown.." pontos corretos")
            if sample.charged then
                local correct=true
                for i,pip in ipairs(v.pips) do
                    local marked=i<=sample.max and sample.charged[i]==true
                    if pip.charge:IsShown()~=marked then correct=false end
                end
                check("charged_points",correct,"losango ausente ou em ponto incorreto")
            end
            check("player_idle",not s.root:GetScript("OnUpdate") and not v.health.status:GetScript("OnUpdate")
                and not v.power.status:GetScript("OnUpdate"),"OnUpdate ativo em repouso")
            shot(sample.id,size,s.root)
        end
    end
    ui.UseFixture(nil)
    bars.UseFixture(nil)
    addon.PlayerFrameUI.TestVisible(false)
end

-- Uma resposta protegida de IsTruncated não comprova que o texto cabe.
function API.BarTextCheck(frames)
    local visible,fit=true,true
    for _,unit in ipairs(frames) do
        for _,bar in ipairs({unit.health,unit.power}) do
            local shown=false
            for _,label in ipairs({bar.value,bar.percent}) do
                if call(label,"IsShown")==true then
                    shown=true
                    local truncated=call(label,"IsTruncated")
                    if truncated==true then fit=false
                    elseif truncated~=false and fit then fit=nil end
                end
            end
            if not shown then visible=false end
        end
    end
    return visible,fit
end

-- Janela do alvo (0.70.0), nas mesmas condições. A cena alvo_hostil mostra as duas janelas unidas às barras.
local function targetScenes(settings,bars)
    local ui,native,player=addon.TargetFrameUI,addon.NativeTarget,addon.PlayerFrameUI
    local function report(check,passed,detail) result({scene="janela_alvo",check=check,passed=passed==true,detail=detail}) end
    if ui then ui.TestVisible(true) end
    if not ui or not ui.Surface() then report("opened",false,"Janela do alvo indisponível"); return end
    report("replaced_off",API.AuditUnit(native,run.writer,"janela_alvo"))
    local nativeMode=native.Full() and "inteiro oculto" or "casca"
    report("target_native_mode",native.Active(),nativeMode)
    local clean,detail=ui.SecureFields()
    if run.actionAudit and not clean then run.actionAudit={ok=false,detail=detail} end
    report("secure_fields",clean,detail)
    report("auras_ready",ui.Surface().view.grouped==true,"contêiner de efeitos indisponível")
    run.writer.Skip({scene="janela_alvo",check="hardware_click",
        detail="Com um alvo, clique na janela e use o botão direito para abrir o menu, dentro e fora de combate."})
    addon.TargetFrameUI.TestVisible(false)
    report("session_kept",not ui.Surface() and native.Active())
    addon.TargetFrameUI.TestVisible(true)
    report("target_reenabled",ui.Surface()~=nil and native.Active())
    if not ui.Surface() then return end
    ui.TestCombat(true)
    addon.TargetFrameUI.TestVisible(false)
    local deferred=ui.Surface() and ui.Surface().pending and native.Active()
    ui.TestCombat(false)
    addon.TargetFrameUI.TestVisible(true)
    ui.Layout()
    report("combat",deferred==true and ui.Surface()~=nil and not ui.Surface().pending)
    local actions,own=addon.SelfTestFixtures.Actions(),addon.SelfTestFixtures.Player()[1]
    local samples=addon.SelfTestFixtures.Target()
    for _,format in ipairs(addon.SelfTestFixtures.BarText()) do
        local sample=addon.SelfTestFixtures.Target()[1]
        sample.id,sample.rows,sample.barText=format.id,2,format
        sample.health={percent=62,text="2,4 mi",current=2400000,maximum=3870000}
        sample.power={percent=55,text="55",current=55,maximum=100}
        samples[#samples+1]=sample
    end
    for _,scope in ipairs({"all","bars","art"}) do
        local sample=addon.SelfTestFixtures.Target()[1]
        sample.id,sample.rows,sample.pair,sample.fade="esmaecer_"..scope,2,true,scope
        samples[#samples+1]=sample
    end
    for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
        settings.Apply({textSize=size,themeAuto=false,theme=useTheme()})
        for _,sample in ipairs(samples) do
            settings.Set("actionRows",tostring(sample.rows))
            addon.PlayerFrameUI.TestVisible(sample.pair==true)
            bars.UseFixture(actions,1)
            if sample.pair and player then
                if sample.barText then
                    local example=addon.SelfTestFixtures.Player()[1]
                    example.barText=sample.barText
                    example.health={percent=94,text="184,2 mil",current=184200,maximum=196000}
                    example.power={percent=78,text="39 mil",current=39000,maximum=50000}
                    player.UseFixture(example)
                else player.UseFixture(own) end
            end
            ui.UseFixture(sample)
            wait(API.SETTLE)
            local s=ui.Surface()
            local v=s.view
            local function check(name,ok,why)
                result({scene=sample.id,textSize=size,check=name,passed=ok==true,detail=ok~=true and why or nil})
            end
            local rect,block,screen=rectOf(s.root),rectOf(bars.Surface().root),rectOf(UIParent)
            check("target_dock",rect and block and screen and rect.left>=block.left+block.width-1
                and rect.left+rect.width<=screen.width+1 and math.abs(rect.bottom-block.bottom)<=1,"fora do lugar ao lado das barras")
            local texts=sample.empty and {vazio=v.none} or {nome=v.name,["nível"]=v.level,vida=v.health.value,["vida %"]=v.health.percent,
                recurso=v.power.value,["recurso %"]=v.power.percent}
            local glass=s.view.theme.glass==true
            -- No chefe, a caveira ocupa o lugar do nível.
            if glass and sample.rank=="worldboss" then texts["nível"]=nil end
            local cut={}
            if sample.barText then
                texts.vida,texts["vida %"],texts.recurso,texts["recurso %"]=nil,nil,nil,nil
                local ownSurface=player and player.Surface()
                local frames={v,ownSurface and ownSurface.view}
                local visible,fit=API.BarTextCheck(frames)
                check("bar_text_visible",ownSurface~=nil and visible,"texto ausente")
                if fit==nil then
                    run.writer.Skip({scene=sample.id,textSize=size,check="bar_text_fit",detail="IsTruncated indisponível"})
                else
                    check("bar_text_fit",fit,"texto cortado")
                end
            end
            for name,label in pairs(texts) do
                if call(label,"IsVisible")~=true or call(label,"IsTruncated")==true then cut[#cut+1]=name end
            end
            table.sort(cut)
            if not sample.empty then
                check("target_insignia",v.frame:IsShown()==(glass and sample.rank~=nil) and v.flag:IsShown()==(glass and sample.pvp~=nil)
                    and v.medal:IsShown()==(glass and sample.kind~=nil) and v.boss:IsShown()==(glass and sample.rank=="worldboss"),
                    "moldura, estandarte ou medalhão trocado")
                if sample.id=="alvo_humanoide_silhueta" then
                    check("humanoid_fallback",glass and v.figure:IsShown() and not v.portrait:GetTexture(),"busto ausente ou retrato por cima")
                end
            end
            check("target_text",#cut==0,"cortado ou escondido: "..table.concat(cut,", "))
            check("target_empty",v.empty:IsShown()==(sample.empty==true) and v.front:IsShown()~=v.empty:IsShown(),"emblema e conteúdo trocados")
            if sample.fade then
                local block=bars.Surface()
                local initial,why=API.FadeArtwork(block)
                addon.CenterFade.Preview(sample.fade)
                local alpha=API.FadeAlpha
                local unit=sample.fade=="all" and .25 or 1
                local row=sample.fade=="art" and 1 or .25
                local art=sample.fade=="bars" and 1 or .25
                local ownSurface=player and player.Surface()
                local artwork,detail=API.CheckFadeArtwork(initial,art)
                check("fade_scope",ownSurface and alpha(s.root,unit) and alpha(ownSurface.root,unit)
                    and alpha(block.rows[1].frame,row) and artwork,why or detail or "alfa das janelas ou da linha")
            end
            check("target_idle",not s.root:GetScript("OnUpdate") and not v.health.status:GetScript("OnUpdate")
                and not v.power.status:GetScript("OnUpdate"),"OnUpdate ativo em repouso")
            shot(sample.id,size,s.root)
            if sample.fade then addon.CenterFade.Preview(nil) end
        end
    end
    for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
        settings.Apply({textSize=size,actionRows="2",themeAuto=false,theme=useTheme()})
        local base=addon.SelfTestFixtures.Target()[1]
        if player then player.TestVisible(true); player.UseFixture(own) end
        bars.UseFixture(actions,1)
        ui.UseFixture(base)
        for _,sample in ipairs({
            {id="conjuracao_alvo",cast="cast",tot="normal"},
            {id="canalizacao_alvo",cast="channel",tot="you"},
            {id="conjuracao_escudo",cast="shield",tot="dead"},
            {id="conjuracao_interrompida",cast="interrupted",progress=.34},
            {id="conjuracao_concluida",cast="done",progress=1},
            {id="conjuracao_indisponivel",cast="unknown",progress=false,tot="normal"},
            {id="conjuracao_nome_longo",cast="cast",tot="normal",
                spell="Evocação dos Guardiões do Observatório Crepuscular",
                name="Emissária da Guarda do Santuário das Estrelas"},
            {id="conjuracao_ausente",tot="normal"},
            {id="alvo_do_alvo_ausente",cast="cast"},
            {id="placas_do_alvo_ausentes"},
            {id="ameaca_baixa",threat=0,percent=18},
            {id="ameaca_media",threat=1,percent=62},
            {id="ameaca_alta",threat=2,percent=91,quest=true,cast="cast",tot="normal"},
            {id="ameaca_maxima",threat=3,percent=100},
            {id="ameaca_indisponivel",threat=false,percent=false},
            {id="chefe_de_missao",quest=true},
        }) do
            local envelope=ui.TestExtras(sample)
            local surface=ui.Surface()
            local plates=surface and surface.extras
            result({scene=sample.id,textSize=size,check="target_plates",passed=plates~=nil
                and (call(plates.cast.frame,"IsShown")==true)==(sample.cast~=nil)
                and (call(plates.tot.frame,"IsShown")==true)==(sample.tot~=nil)
                and (call(plates.threat.frame,"IsShown")==true)==(sample.threat~=nil)
                and (call(plates.quest.frame,"IsShown")==true)==(sample.quest==true)
                and (sample.threat==nil or call(plates.threat.text,"GetText")==
                    (sample.threat==false and "—" or sample.percent.."%"))})
            if envelope then shot(sample.id,size,envelope) end
        end
        ui.TestExtras(nil)
    end
    ui.UseFixture(nil)
    if player then player.UseFixture(nil) end
    bars.UseFixture(nil)
    addon.PlayerFrameUI.TestVisible(false)
    addon.TargetFrameUI.TestVisible(false)
end

local function statusScenes()
    local ui=addon.StatusBarsUI
    if not ui or not ui.Available() then
        run.writer.Skip({scene="barras_status",check="opened",detail="barras indisponíveis neste cliente"})
        return
    end
    local settings=run.deps.Settings
    local samples=addon.SelfTestFixtures.StatusBars()
    local corners=addon.CornersUI
    local actions=addon.ActionBarsUI
    local sampleActions=addon.SelfTestFixtures.Actions()
    local cornerDefaults={actionBarsEnabled=true,actionRows="1",cornersEnabled=true,pieceAlpha=addon.Settings.Describe("pieceAlpha").default}
    for _,side in ipairs({"Left","Right"}) do
        for index=1,5 do
            local key="corner"..side..index
            cornerDefaults[key]=addon.Settings.Describe(key).default
        end
    end
    settings.Apply(cornerDefaults)
    if run.deps.Profiles then
        local pieces=run.deps.Profiles.Pieces()
        pieces.cornerLeft,pieces.cornerRight=nil,nil
        run.deps.Profiles.SetPieces(pieces)
    end
    corners.SetLfgForTest("off")
    for _,size in ipairs(addon.SelfTest.TEXT_SIZES) do
        settings.Apply({textSize=size,themeAuto=false,theme=useTheme(),cornersEnabled=true})
        for _,sample in ipairs(samples) do
            if actions then actions.UseFixture(sample.dock and sampleActions or nil) end
            ui.UseFixture(sample); wait(API.SETTLE)
            local s=ui.Surface()
            local function check(key,passed,detail)
                result({scene=sample.id,textSize=size,check=key,passed=passed==true,detail=passed~=true and detail or nil})
            end
            check("opened",call(s.root,"IsVisible")==true,"raiz ausente ou invisível")
            local xpVisible,repVisible=call(s.xp,"IsVisible")==true,call(s.rep,"IsVisible")==true
            check("status_rows",xpVisible==(sample.xp~=nil) and repVisible==(sample.rep~=nil),
                string.format("EXP %s (esperado %s), reputação %s (esperado %s)",tostring(xpVisible),tostring(sample.xp~=nil),
                    tostring(repVisible),tostring(sample.rep~=nil)))
            check("status_idle",not call(s.root,"GetScript","OnUpdate"),"OnUpdate ativo na composição de repouso")
            local rail=call(s.rail,"IsVisible")==true and rectOf(s.rail)
            local expected=sample.xp~=nil or sample.rep~=nil
            local collisions={}
            if rail then
                local c=corners.Surface()
                local function inspect(name,frame)
                    local rect=call(frame,"IsVisible")==true and rectOf(frame)
                    if rect and overlaps(rail,rect) then collisions[#collisions+1]=name end
                end
                inspect("left",c.left); inspect("right",c.right)
                if actions and actions.Surface() then inspect("ações",actions.Surface().root) end
                for name,button in pairs(c.buttons or {}) do inspect(name,button) end
                if xpVisible and repVisible and overlaps(rectOf(s.xp),rectOf(s.rep)) then
                    collisions[#collisions+1]="experiência e reputação"
                end
            end
            check("status_overlap",(type(rail)=="table")==expected and #collisions==0,
                #collisions>0 and "sobreposição: "..table.concat(collisions,", ") or "visibilidade da faixa divergente")
            if sample.xp then
                local shownRest,expectedRest=call(s.xp.tick,"IsShown"),sample.xp.forecast~=nil
                check("status_rest",shownRest==expectedRest,"previsão "..tostring(shownRest).." (esperado "..tostring(expectedRest)..")")
                local gain=sample.gain
                local expectedGain=gain~=nil and gain.to>gain.from
                local expectedFlash=gain~=nil and gain.flash==true
                local shownGain,shownFlash=s.xp.gain:IsShown(),s.xp.highlight:IsShown()
                check("status_gain",shownGain==expectedGain and shownFlash==expectedFlash,
                    string.format("ganho %s (esperado %s), brilho %s (esperado %s)",tostring(shownGain),tostring(expectedGain),
                        tostring(shownFlash),tostring(expectedFlash)))
                local shownNotice,expectedNotice=s.banner:IsShown(),sample.notice~=nil
                check("status_level",shownNotice==expectedNotice,
                    string.format("aviso %s (esperado %s)",tostring(shownNotice),tostring(expectedNotice)))
            end
            if sample.rep then
                local id=s.rep.data and s.rep.data.id
                local value=call(s.rep.progress,"GetValue")
                local label=call(s.rep.text,"GetText") or ""
                check("status_reputation",id==sample.rep.id and (not sample.rep.reward or value==sample.rep.max)
                    and (not sample.rep.account or label:find(addon.StatusBarsUI.AccountLabel(),1,true)~=nil),
                    string.format("facção %s/%s, valor %s/%s, texto %s",tostring(id),tostring(sample.rep.id),tostring(value),tostring(sample.rep.max),label))
            end
            if sample.dock then
                local c=addon.CornersUI.Surface()
                local height=UIParent:GetHeight()
                for _,side in ipairs({"left","right"}) do
                    local rect=rectOf(c[side])
                    local dock=s.dock
                    local foot=c[side] and c[side].footStroke and call(c[side].footStroke[1],"IsShown")==true
                    check("status_dock_"..side,rect~=nil and ((not dock and not foot)
                        or (dock and foot and math.abs(height-rect.bottom-dock.top)<=1)),
                        string.format("pé %s, base %s, faixa %s",tostring(foot),tostring(rect and height-rect.bottom),tostring(dock and dock.top)))
                end
            end
            shot(sample.id,size,s.root)
        end
    end
    actionScenes(settings,samples)
    if actions and actions.Surface() and addon.PlayerFrameUI and global("PlayerFrame") then playerScenes(settings,actions) end
    if actions and actions.Surface() and addon.TargetFrameUI and global("TargetFrame") then targetScenes(settings,actions) end
    ui.UseFixture(false)
    corners.SetLfgForTest(nil)
end
undo.status=function()
    if addon.CenterFade then addon.CenterFade.Preview(nil) end
    for _,ui in ipairs(addon.UnitFrame and addon.UnitFrame.list or {}) do ui.TestCombat(false); ui.UseFixture(nil) end
    if addon.PetBarUI then addon.PetBarUI.UseFixture(nil) end
    if addon.StanceBarUI then addon.StanceBarUI.UseFixture(nil) end
    if addon.ActionBarsUI then addon.ActionBarsUI.TestCombat(false); addon.ActionBarsUI.UseFixture(nil) end
    if addon.StatusBarsUI then addon.StatusBarsUI.UseFixture(false) end
    if addon.CornersUI then addon.CornersUI.SetLfgForTest(nil) end
end

local function body()
    local F = addon.SelfTestFixtures
    local scenes = {
        { id = "conversa", hud = true, model = F.Gossip },
        { id = "missao_oferta", hud = true, paper = true, model = function() return F.Quest("OFFER") end },
        { id = "missao_progresso", hud = true, paper = true, model = function() return F.Quest("PROGRESS") end },
        { id = "missao_conclusao", hud = true, paper = true, model = function() return F.Quest("COMPLETE") end },
        -- Comércio com a bolsa ao lado. 0.59.2: a aba Bolsas do NerdWow (troca da bolsa ligada) com a composição fictícia
        -- do autoteste; até a 0.59.1 eram as bolsas da Blizzard com o inventário real, e o print mudava com ele.
        { id = "vendedor", hud = true, paper = true, merchant = true, nativeBags = true, fixtureBags = true, bagEnabled = true,
            model = function() return addon.Merchant.Snapshot(F.Merchant()) end },
        { id = "livro", book = true },
        { id = "edicao", edit = true },
        { id = "cantos", corners = true },
        { id = "notificacoes", notify = true },
        { id = "minimapa", minimap = true },
        { id = "bolsas", bags = true },
        { id = "economia", economy = true },
        { id = "organizar", organize = true },
        { id = "janelas", windows = true },
    }
    if addon.CenterFade then addon.CenterFade.Suspend("test",true) end
    run.writer.StartCaptures()
    run.nativeScroll,run.touchedScroll={},{}
    if addon.StatusBarsUI then addon.StatusBarsUI.UseFixture(false) end
    run.restoreScroll=addon.Window.RememberScroll()
    scrollFrames(UIParent,function(frame)
        if call(frame,"GetObjectType")=="ScrollFrame" then
            run.nativeScroll[frame]={vertical=call(frame,"GetVerticalScroll"),horizontal=call(frame,"GetHorizontalScroll")}
        end
    end,false,{})
    addon.ConfigurationUI.Close()
    local bag = addon.BagWindow.Surface and addon.BagWindow.Surface()
    if bag and bag.shown and addon.BagsWindowUI then addon.BagsWindowUI.Toggle(false) end
    if addon.ActionBarsUI and global("C_ActionBar") then run.deps.Settings.Apply({actionBarsEnabled=true,actionRows="3",petBar="off",stanceBar="off"}) end
    if addon.PlayerFrameUI then addon.PlayerFrameUI.TestVisible(false) end
    if addon.TargetFrameUI then addon.TargetFrameUI.TestVisible(false) end
    run.deps.Settings.Set("dialogEnabled", true)
    run.deps.Settings.Set("hideGameUI", true)
    -- Antes da camada de referência, medir também a âncora real do perfil.
    local notices=addon.NotificationsUI
    if notices and notices.Surface and run.deps.Profiles and notices.Surface().root then
        notices.Layout()
        local screen=rectOf(UIParent)
        local actual=rectOf(notices.Surface().root)
        local expected=screen and addon.Pieces.Place("notifications",screen.width,screen.height,nil,
            run.deps.Profiles.Pieces(),{scale=run.deps.Settings.Read("interfaceScale"),alpha=run.deps.Settings.Read("pieceAlpha")})
        if expected and expected.shown~=false then
            result({scene="notificacoes",check="notifications_position",passed=actual~=nil
                and math.abs(actual.left+actual.width-expected.left-expected.width)<=1
                and math.abs(screen.height-actual.bottom-actual.height-expected.top)<=1,
                detail="Âncora do perfil antes da escala de referência"})
        end
    end
    referenceScale()
    -- 0.56.2: as cenas medem as janelas no tamanho e na posição padrão e sem o estado lembrado. A camada e o winState do
    -- jogador já estão em run.pieces e run.settings e voltam no fim (cleanup), inclusive numa interrupção.
    -- 0.58.0: e a camada do autoteste (Window.UseTestLayer) mantém todas as janelas, o minimapa, os cantos e as
    -- notificações no lugar e no tamanho padrão até o fim, mesmo que algo grave a posição do jogador no meio.
    if run.deps.Profiles then
        addon.Window.UseTestLayer(run.deps.Profiles.Pieces())
        run.deps.Profiles.SetPieces(addon.Window.DefaultLayout(run.deps.Profiles.Pieces()))
    end
    -- 0.59.2: o canto direito passa à base fixa de referência (Corners.REFERENCE_RIGHT_BOTTOM) mesmo se a camada do
    -- jogador já era a padrão (SetPieces sem mudança não refaz os cantos).
    if addon.CornersUI and addon.CornersUI.Schedule then addon.CornersUI.Schedule() end
    run.deps.Settings.Set("winState", "")
    addon.Window.ForgetRecall()
    -- 0.56.3: o autoteste abre e fecha a bolsa por código, e isso não é o jogador vendo os itens: a bolsa lê a marca de
    -- item novo do jogo, mas não a tira. Devolvido em cleanup.
    if addon.BagButtons and addon.BagButtons.UseNewItems then
        local game = addon.BagButtons.NewItemsSource()
        addon.BagButtons.UseNewItems({ IsNew = game.IsNew, Remove = function() end, Key = game.Key, Guids = game.Guids })
        -- 0.56.4: nem a memória de itens vistos do personagem é gravada (lida, sim).
        local memory = addon.BagButtons.SeenMemory()
        addon.BagButtons.UseSeenMemory({ Has = memory.Has, Add = function() return false end })
    end
    local glass = addon.DialogueThemes.Resolve(nil, nil, addon.SelfTest.THEME_APPROVED)
    run.deps.Settings.Apply({ glassOpacity = glass.glassOpacity, glassFrost = glass.glassFrost })
    for _, scene in ipairs(scenes) do
        if scene.book then runScene(scene.id, "book", bookScene, scene)
        elseif scene.edit then runScene(scene.id, "edit", editScene, scene)
        elseif scene.corners then runScene(scene.id, "corners", cornersScene, scene)
        elseif scene.notify then runScene(scene.id, "notify", notificationsScene, scene)
        elseif scene.minimap then runScene(scene.id, "minimap", minimapScene, scene)
        elseif scene.bags then runScene(scene.id, "bags", bagsScene, scene)
        elseif scene.economy then
            runScene("economia", "account", accountScene)
            runScene("colecoes", "account", accountScene, true)
            runScene("missoes", "account", accountScene, false, true)
        elseif scene.organize then runScene(scene.id, "organize", organizeScene, scene)
        elseif scene.windows then runScene(scene.id, "windows", windowsScene)
        else runScene(scene.id, "view", viewScene, scene) end
        if not run then return end
    end
    runScene("chat","chat",chatScene)
    if run then runScene("barras_status","status",statusScenes) end
    if run then runScene("desempenho","performance",performanceScene) end
end

-- Contrato com a composição -------------------------------------------------------------------
-- deps = { Settings, Store, Effects, MinimapSurface(), Busy(), Report(status, summary) }
local function beginReport(store,info)
    local writer=assert(store.Begin(info))
    local recent=store.Latest()
    local opened=recent~=nil and recent.status=="running" and recent.startedAt==info.startedAt
        and recent.bankKind==info.bankKind
    writer.Result({scene="geral",check="report_open",passed=opened,
        detail=not opened and "a execução atual não apareceu no relatório" or nil})
    return writer
end

local function banksBody()
    local stopped
    wait(.75)
    for index,kind in ipairs(run.bankKinds) do
        run.bankIndex,run.bankKind,run.bankRecorded=index,kind,false
        run.bankIssue,run.bankResult=nil,nil
        if index>1 then
            run.info.bankKind=kind
            run.info.startedAt=now()
            run.writer=beginReport(run.deps.Store,run.info)
        end
        local reason=stopped and "prova anterior interrompida"
        if not reason then
            run.bankProofActive=true
            reason=addon.BankProof.Run(wait,function(check,passed,detail)
                local entry={scene="autoteste_bancos",check=check,detail=detail,passed=passed}
                if passed==nil then run.writer.Skip(entry) else result(entry) end
            end,kind)
        end
        run.bankIssue=reason
        local proof=addon.BankProof.Stop(reason)
        run.bankResult,run.bankProofActive=proof,false
        stopped=stopped or reason and proof and proof.attempted>0
        result({scene="autoteste_bancos",check="estado_final",passed=reason==nil,detail=reason})
        if not reason and proof and proof.moves>0 then
            local native=global(kind=="guilda" and "GuildBankFrame" or "BankFrame")
            local tooltip=global("GameTooltip")
            if tooltip and tooltip.Hide then tooltip:Hide() end
            run.variant=kind
            useTheme()
            shot("autoteste_bancos",nil,native)
            run.variant=nil
        end
        recordBank(run.writer,kind,reason,proof)
        run.bankRecorded=true
        if index<#run.bankKinds then
            if run.writer.JournalEvidence and addon.JournalLoot then run.writer.JournalEvidence(addon.JournalLoot.Status()) end
            local status=run.writer.Finish(nil,now())
            run.deps.Report(status,run.writer.Summary())
            wait(0)
        end
    end
end
function API.Start(deps)
    local function reject(code)
        if deps.Banks then API.BankRefused(deps.Store,code) end
        return nil,code
    end
    if run then return reject("self_test_running") end
    if addon.BankProof.Active() then return reject("self_test_bank_return") end
    if reloadPending and (not deps.Banks or contaminatedWriter) then showReload(true); return reject("self_test_reload") end
    if addon.ConversationPlatform.InCombat() then return reject("self_test_combat") end
    if deps.Busy() then return reject("self_test_busy") end
    local taintLog = readTaintLog()
    local clientVersion, clientBuild, _, clientInterface = GetBuildInfo()
    local tocInterface = C_AddOns and C_AddOns.GetAddOnMetadata and tonumber(C_AddOns.GetAddOnMetadata(addonName, "Interface"))
    if not tocInterface and C_AddOns and type(C_AddOns.GetAddOnInterfaceVersion) == "function" then
        local ok, value = pcall(C_AddOns.GetAddOnInterfaceVersion, addonName)
        tocInterface = ok and tonumber(plain(value)) or nil
    end
    local width, height = GetPhysicalScreenSize()
    -- A prova dos bancos também registra a recusa quando a proteção não pode ser aberta.
    if not deps.Banks and not guard(true) then guard(false); return reject("self_test_guard") end
    local started, fault = pcall(function()
        prepareReload()
        local bankKinds=deps.Banks and addon.BankProof.Kinds() or nil
        local info={ version = addon.Wow.Version(), clientVersion = plain(clientVersion), clientBuild = plain(clientBuild),
            clientInterface = tonumber(plain(clientInterface)), tocInterface = tocInterface,
            screenWidth = plain(width), screenHeight = plain(height), uiWidth = call(UIParent, "GetWidth"),
            uiHeight = call(UIParent, "GetHeight"), uiScale = call(UIParent, "GetEffectiveScale"), startedAt = now(),
            taintLog = taintLog, bankKind=bankKinds and bankKinds[1] }
        local writer = beginReport(deps.Store,info)
        writer.Skip({scene="geral",check="taint_clean",detail="O addon não pode ler Logs/taint.log. Confira o intervalo da rodada no leitor externo após /reload."})
        local build = addon.SelfTest.CompareBuild(plain(clientVersion), tonumber(plain(clientInterface)), tocInterface)
        writer.Result({ scene = "geral", check = "interface_version", passed = build.passed, detail = build.detail })
        -- Liga o registro de taint para cobrir esta execução; o original volta depois da recarga.
        if taintLog == nil then
            writer.TaintLogControl(nil, "unreadable")
        elseif taintLog >= TAINT_ON then
            writer.TaintLogControl(nil, "already_on")
        else
            local applied, why = writeTaintLog(TAINT_ON)
            if applied then
                taintArmed = true
                if deps.Store.HeldTaintLog() == nil then deps.Store.HoldTaintLog(taintLog) end
            end
            writer.TaintLogControl(applied and TAINT_ON or nil, applied and "applied" or ("refused:" .. tostring(why)))
        end
        run = { deps = deps, writer = writer, token = {}, settings = deps.Settings.Get(), blockedWrites = 0,
            pieces = deps.Profiles and deps.Profiles.Pieces() or nil, info=info,bankKinds=bankKinds,bankKind=info.bankKind }
        if global("debugprofilestop") and not deps.Banks then run.work={} end
        run.co = coroutine.create(deps.Banks and banksBody or body)
        if deps.Banks then showBankGuard(bankKinds[1]=="guilda") end
    end)
    if not started then
        if run then finish("internal_error") else guard(false); if deps.Banks then API.BankRefused(deps.Store,"internal_error") end end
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
function API.Handle(event,source,action)
    if run and (event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN") and plain(source)==addonName then
        run.blockedAction=event.." "..tostring(plain(action) or "")
    end
    if event == "SCREENSHOT_SUCCEEDED" or event == "SCREENSHOT_FAILED" then
        if run and run.shotPending == true then
            run.shotPending = event == "SCREENSHOT_SUCCEEDED" and "ok" or "failed"
            local ok,stamp=pcall(date,"%m%d%y_%H%M%S")
            run.writer.ConfirmShot(run.shotPending,ok and stamp or nil)
        end
        return
    end
    local reason = INTERRUPTS[event]
    if run and run.deps.Banks then
        if event=="PLAYER_LEAVING_WORLD" then reason="bank_closed"
        elseif event~="PLAYER_REGEN_DISABLED" then reason=nil end
    end
    if run and reason then API.Abort(reason) end
    if event == "PLAYER_LOGOUT" and contaminatedWriter then
        contaminatedWriter.EndTaintSession(now(), readTaintLog())
    end
end
