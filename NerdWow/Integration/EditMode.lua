local _, addon = ...
-- Modo de edição das peças (Peças-e-Perfis.md). Só frames comuns do NerdWow, criados fora de combate:
-- nenhum frame protegido é movido ou criado aqui. Cada peça móvel ganha um contorno com o nome dela,
-- no lugar efetivo calculado por Pieces.Place (o mesmo que as vistas usam). Arrastar move o contorno;
-- soltar grava a posição no perfil em uso e as peças abertas se refazem na hora.
local EditMode = {}
addon.EditMode = EditMode

local services, root, toolbar, grid, ghosts, theme
local drag
local open = false

local function rgb(hex) return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 end
local function paint(texture, hex, alpha) local r, g, b = rgb(hex); texture:SetColorTexture(r, g, b, alpha or 1) end
local function safe(callback, stage)
    return function(...)
        local ok, value = addon.DiagnosticAPI.Try(callback, ...)
        if not ok then
            addon.DiagnosticAPI.Record("interface", "edit_mode_failed", value, { stage = stage or "edit_mode" })
            EditMode.Close()
        end
        return value
    end
end
local function combat() return InCombatLockdown() ~= false end
local function screen()
    local viewport = addon.DiagnosticAPI.Dimensions(UIParent)
    return viewport.viewportWidth, viewport.viewportHeight
end
local function typography() return addon.FontAPI.Scale(services.Settings.Read("textSize")) end
local function general()
    return { scale = services.Settings.Read("interfaceScale"), alpha = services.Settings.Read("pieceAlpha") }
end
local function label(parent)
    local object = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    object:SetJustifyH("LEFT"); object:SetJustifyV("MIDDLE"); object:SetWordWrap(false)
    return object
end
local function font(object, role, size, hex)
    addon.FontAPI.Apply(object, role, size)
    object:SetShadowOffset(0, 0)
    if hex then local r, g, b = rgb(hex); object:SetTextColor(r, g, b, 1) end
end

-- Contorno de uma peça: borda, véu e a etiqueta com o nome, como no mockup.
local function ghost(id)
    local frame = ghosts[id]
    if frame then return frame end
    frame = CreateFrame("Button", nil, root)
    frame:RegisterForClicks("LeftButtonUp"); frame:EnableMouse(true)
    frame.veil = frame:CreateTexture(nil, "BACKGROUND"); frame.veil:SetAllPoints()
    frame.edges = {}
    for index = 1, 4 do frame.edges[index] = frame:CreateTexture(nil, "BORDER") end
    frame.chip = frame:CreateTexture(nil, "ARTWORK")
    frame.name = label(frame)
    frame.id = id
    frame:SetScript("OnMouseDown", safe(function(self, button)
        if button == "LeftButton" then EditMode.Begin(self.id) end
    end, "edit_mode_drag"))
    frame:SetScript("OnMouseUp", safe(function() EditMode.Finish() end, "edit_mode_drag"))
    frame:SetScript("OnDoubleClick", safe(function(self) EditMode.Restore(self.id) end, "edit_mode_restore"))
    ghosts[id] = frame
    return frame
end

local function place(frame, rect, t, dragging)
    local s = math.max(1, t.unit)
    frame:ClearAllPoints(); frame:SetPoint("TOPLEFT", root, "TOPLEFT", rect.left, -rect.top)
    frame:SetSize(rect.width, rect.height)
    paint(frame.veil, theme.glow, dragging and .16 or .08)
    local edges, w, h = frame.edges, rect.width, rect.height
    for _, edge in ipairs(edges) do paint(edge, theme.glow, dragging and 1 or .85); edge:ClearAllPoints() end
    edges[1]:SetPoint("TOPLEFT"); edges[1]:SetSize(w, s)
    edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetSize(w, s)
    edges[3]:SetPoint("TOPLEFT"); edges[3]:SetSize(s, h)
    edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetSize(s, h)
    font(frame.name, "number", t.number, theme.onHighlight)
    local spec = addon.Pieces.Get(frame.id)
    frame.name:SetText(spec and spec.title or frame.id)
    local width = frame.name:GetUnboundedStringWidth() + 16 * t.unit
    local height = t.number * 1.5 + 4 * t.unit
    frame.chip:ClearAllPoints(); frame.chip:SetPoint("TOPLEFT", frame, "TOPLEFT", 8 * t.unit, height * .55)
    frame.chip:SetSize(math.min(width, w), height); paint(frame.chip, theme.glow, 1)
    frame.name:ClearAllPoints(); frame.name:SetPoint("LEFT", frame.chip, "LEFT", 8 * t.unit, 0)
    frame.name:SetSize(math.max(1, math.min(width, w) - 16 * t.unit), height)
end

-- Grade: um fio a cada 5 unidades (5% da altura) e o eixo central mais forte. O encaixe é de 1 unidade.
local function drawGrid(width, height)
    local lines, index = grid.lines, 0
    local function line(x, y, w, h, alpha)
        index = index + 1
        local texture = lines[index]
        if not texture then texture = root:CreateTexture(nil, "BACKGROUND"); lines[index] = texture end
        texture:ClearAllPoints(); texture:SetPoint("TOPLEFT", root, "TOPLEFT", x, -y); texture:SetSize(w, h)
        paint(texture, theme.glow, alpha); texture:Show()
    end
    local snap = services.Settings.Read("gridSnap")
    if snap then
        local step = height * 5 / 100
        local x = width / 2 - math.floor(width / 2 / step) * step
        while x < width do line(x, 0, 1, height, .07); x = x + step end
        local y = height / 2 - math.floor(height / 2 / step) * step
        while y < height do line(0, y, width, 1, .07); y = y + step end
    end
    line(width / 2, 0, 1, height, .22); line(0, height / 2, width, 1, .22)
    for extra = index + 1, #lines do lines[extra]:Hide() end
end

local function resolveTheme()
    local location, character = addon.ConfigurationUI.Context()
    return addon.DialogueThemes.Resolve(location, character, addon.DialogueThemes.Fixed({
        themeAuto = services.Settings.Read("themeAuto"), theme = services.Settings.Read("theme") }))
end

-- Lugar efetivo de cada peça móvel para a camada dada (a do perfil, ou a do arrasto em curso).
function EditMode.Rects(layout)
    local width, height = screen()
    local t = typography()
    local result = {}
    for _, spec in ipairs(addon.Pieces.List()) do
        if spec.movable then
            local rect = addon.Pieces.Place(spec.id, width, height, t, layout or services.Profiles.Pieces(), general())
            if rect then result[spec.id] = rect end
        end
    end
    return result, width, height, t
end

function EditMode.Refresh()
    if not open then return end
    theme = resolveTheme()
    local rects, width, height, t = EditMode.Rects(drag and drag.layout)
    drawGrid(width, height)
    for id, frame in pairs(ghosts) do if not rects[id] then frame:Hide() end end
    for id, rect in pairs(rects) do
        local frame = ghost(id)
        frame:Show(); place(frame, rect, t, drag and drag.id == id)
    end
    toolbar.Layout(width, t)
end

-- Arrasto: posição de partida, cursor em unidades do UIParent, encaixe e par conforme o capítulo Geral.
local function cursor()
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    return x / scale, y / scale
end
function EditMode.Begin(id)
    if not open or combat() then return end
    local layout = services.Profiles.Pieces()
    local width, height = screen()
    local placed = addon.Pieces.Place(id, width, height, typography(), layout, general())
    if not placed then return end
    local x, y = cursor()
    drag = { id = id, startX = x, startY = y, fromX = placed.x, fromY = placed.y, layout = layout }
    root:SetScript("OnUpdate", safe(function() EditMode.Move() end, "edit_mode_drag"))
end
-- Move pelo cursor (ou por um deslocamento dado, usado pelo autoteste) sem gravar ainda.
function EditMode.Move(dx, dy)
    if not drag then return end
    if not dx then
        local x, y = cursor()
        dx, dy = x - drag.startX, y - drag.startY
    end
    local width, height = screen()
    local layout = addon.Pieces.Drag(drag.id, width, height, typography(), services.Profiles.Pieces(), general(),
        drag.fromX, drag.fromY, dx, dy, { snap = services.Settings.Read("gridSnap"), pair = services.Settings.Read("pairMove") })
    if layout then drag.layout = layout end
    EditMode.Refresh()
end
function EditMode.Finish()
    if not drag then return end
    local layout = drag.layout
    drag = nil
    root:SetScript("OnUpdate", nil)
    services.Profiles.SetPieces(layout)
    EditMode.Refresh()
end
-- Dois cliques: a peça (e a parceira, com Mover em par) volta ao lugar padrão.
function EditMode.Restore(id)
    if not open then return end
    drag = nil; root:SetScript("OnUpdate", nil)
    local layout = addon.Pieces.Restore(services.Profiles.Pieces(), id, { pair = services.Settings.Read("pairMove") })
    if layout then services.Profiles.SetPieces(layout) end
    EditMode.Refresh()
end

local function build()
    root = CreateFrame("Frame", nil, UIParent)
    root:Hide(); root:SetAllPoints(UIParent); root:SetFrameStrata("FULLSCREEN_DIALOG")
    root:EnableMouse(false); root:EnableKeyboard(true); root:SetPropagateKeyboardInput(true)
    ghosts, grid = {}, { lines = {} }
    root:SetScript("OnKeyDown", safe(function(_, key)
        root:SetPropagateKeyboardInput(key ~= "ESCAPE")
        if key == "ESCAPE" then EditMode.Close() end
    end, "edit_mode_keys"))
    root:SetScript("OnKeyUp", function() root:SetPropagateKeyboardInput(true) end)
    -- Barra no alto da tela: o que fazer, a grade e Concluir.
    local bar = CreateFrame("Frame", nil, root); bar:EnableMouse(true)
    local fill, rule = bar:CreateTexture(nil, "BACKGROUND"), bar:CreateTexture(nil, "BORDER")
    fill:SetAllPoints(); rule:SetPoint("BOTTOMLEFT"); rule:SetPoint("BOTTOMRIGHT")
    local title, hint = label(bar), label(bar)
    local function button(text)
        local b = CreateFrame("Button", nil, bar); b:RegisterForClicks("LeftButtonUp")
        b.fill = b:CreateTexture(nil, "BACKGROUND"); b.fill:SetAllPoints()
        b.label = label(b); b.label:SetAllPoints(); b.label:SetJustifyH("CENTER"); b.caption = text
        return b
    end
    local snap, done = button(""), button(addon.Text.editDone)
    snap:SetScript("OnClick", safe(function() services.Settings.Toggle("gridSnap"); EditMode.Refresh() end, "edit_mode_grid"))
    done:SetScript("OnClick", safe(function() EditMode.Close() end, "edit_mode_close"))
    toolbar = { frame = bar, snap = snap, done = done }
    function toolbar.Layout(width, t)
        local u = t.unit
        paint(fill, theme.night, .88); paint(rule, theme.glow, .6); rule:SetHeight(math.max(1, u))
        font(title, "heading", t.heading, theme.glow); title:SetText(addon.Text.editTitle)
        font(hint, "note", t.note, theme.subtitle); hint:SetText(addon.Text.editHint)
        snap.caption = services.Settings.Read("gridSnap") and addon.Text.editGridOn or addon.Text.editGridOff
        local x, buttons = 18 * u, {}
        for _, b in ipairs({ snap, done }) do
            local primary = b == done
            font(b.label, "heading", t.heading, primary and theme.onHighlight or theme.subtitle)
            b.label:SetText(b.caption)
            b:SetSize(b.label:GetUnboundedStringWidth() + 28 * u, t.heading * 1.6 + 10 * u)
            paint(b.fill, primary and theme.highlight or theme.glow, primary and 1 or .14)
            buttons[#buttons + 1] = b
        end
        local titleWidth = title:GetUnboundedStringWidth()
        local hintWidth = hint:GetUnboundedStringWidth()
        local barWidth = math.min(width - 40 * u, 18 * u + titleWidth + 18 * u + hintWidth + 18 * u
            + snap:GetWidth() + 10 * u + done:GetWidth() + 18 * u)
        local barHeight = math.max(done:GetHeight(), t.heading * 1.4) + 20 * u
        bar:ClearAllPoints(); bar:SetPoint("TOP", root, "TOP", 0, -14 * u); bar:SetSize(barWidth, barHeight)
        title:ClearAllPoints(); title:SetPoint("LEFT", bar, "LEFT", x, 0); title:SetSize(titleWidth + 2, barHeight)
        local room = math.max(1, barWidth - 18 * u - titleWidth - 18 * u - snap:GetWidth() - done:GetWidth() - 46 * u)
        hint:ClearAllPoints(); hint:SetPoint("LEFT", title, "RIGHT", 18 * u, 0); hint:SetSize(math.min(hintWidth + 2, room), barHeight)
        done:ClearAllPoints(); done:SetPoint("RIGHT", bar, "RIGHT", -18 * u, 0)
        snap:ClearAllPoints(); snap:SetPoint("RIGHT", done, "LEFT", -10 * u, 0)
    end
end

function EditMode.Initialize(options) services = options end
function EditMode.IsOpen() return open end
-- Abre fora de combate. O livro fecha antes, para as peças ficarem à vista.
-- quiet: sem aviso no chat (autoteste).
function EditMode.Open(quiet)
    if not services then addon.Wow.Print(addon.Text.configNotReady); return false end
    if combat() then addon.Wow.Print(addon.Text.editCombat); return false end
    local ok, fault = addon.DiagnosticAPI.Try(function()
        if addon.ConfigurationUI.IsOpen() then addon.ConfigurationUI.Close() end
        if not root then build() end
        open = true; drag = nil
        root:Show(); root:EnableKeyboard(true); root:SetPropagateKeyboardInput(true)
        EditMode.Refresh()
    end)
    if not ok then
        open = false; if root then root:Hide() end
        addon.DiagnosticAPI.Record("interface", "edit_mode_failed", fault, { stage = "edit_mode_open" })
        addon.Wow.Print(addon.Text.editFailed); return false
    end
    if not quiet then addon.Wow.Print(addon.Text.editOpened) end
    return true
end
-- Fecha guardando o que já foi feito (um arrasto em curso é gravado como está).
function EditMode.Close()
    if not open then return end
    if drag then EditMode.Finish() end
    open = false
    if root then root:SetScript("OnUpdate", nil); root:EnableKeyboard(false); root:Hide() end
end
-- Combate começou: sai salvando e avisa. Fim de combate não reabre nada.
function EditMode.Handle(event)
    if event == "PLAYER_REGEN_DISABLED" and open then
        EditMode.Close()
        addon.Wow.Print(addon.Text.editCombatLeft)
    elseif event == "PLAYER_LEAVING_WORLD" then EditMode.Close() end
end
-- Inspeção (autoteste): raiz, contornos visíveis e a barra.
function EditMode.Surface()
    if not root then return nil end
    local list = {}
    for id, frame in pairs(ghosts) do if frame:IsShown() then list[id] = frame end end
    return { root = root, ghosts = list, toolbar = toolbar and toolbar.frame, shown = open }
end
