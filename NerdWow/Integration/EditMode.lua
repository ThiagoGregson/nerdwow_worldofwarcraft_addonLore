local _, addon = ...
-- Modo de edição das peças (Peças-e-Perfis.md). Desenho: o modo de edição do livro aprovado na 0.19.0
-- (.screen.cfg-edit, .cfg-grid e [data-cfg-key]); a Tela 2 nova do mockup (tela-2-configuracoes.html, cw-*)
-- não tem modo de edição funcional.
-- Só frames comuns do NerdWow, criados fora de combate: nenhum frame protegido é movido ou criado aqui.
-- Cada peça móvel ganha um contorno tracejado com o nome dela,
-- no lugar efetivo calculado por Pieces.Place (o mesmo que as vistas usam). Arrastar move o contorno;
-- soltar grava a posição no perfil em uso e as peças abertas se refazem na hora.
local EditMode = {}
addon.EditMode = EditMode

local services, root, grid, ghosts, theme, stamp
local drag
-- Fonte da posição do cursor, em pixels da tela como GetCursorPosition. nil = o cursor real. O autoteste
-- injeta posições sintéticas e percorre o mesmo caminho do arrasto (OnMouseDown, OnUpdate, OnMouseUp):
-- o mouse do sistema nunca é movido nem simulado.
local cursorSource
local open = false
local ART = addon.BookArt
local WHITE = "Interface\\Buttons\\WHITE8X8"
-- Quadros seguros: o contorno mostra o lugar, sem arrasto.
local FIXED = { actionBars = "Bloco central", playerFrame = "Janela do jogador", targetFrame = "Janela do alvo" }

local function rgb(hex) return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 end
local function tint(texture, hex, alpha) local r, g, b = rgb(hex); texture:SetVertexColor(r, g, b, alpha or 1) end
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
-- u do mockup (.screen): min(1% da largura, 1,7778% da altura).
local function mockupUnit(width, height) return math.min(width / 100, height * 1.7778 / 100) end
-- Um pixel físico em unidades do UIParent (o outline de 1px do mockup).
local function pixel(height)
    local factor = PixelUtil and PixelUtil.GetPixelToUIUnitFactor and PixelUtil.GetPixelToUIUnitFactor()
    local scale = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    if type(factor) == "number" and factor > 0 and scale > 0 then return factor / scale end
    return 1
end
local function texture(parent, layer, sub, name)
    local object = parent:CreateTexture(nil, layer, nil, sub)
    if name then
        local art = ART[name]
        object:SetTexture(art.path, name == "dash" and "REPEAT" or nil, name == "dash" and "REPEAT" or nil, name == "dash" and "NEAREST" or nil)
    else object:SetTexture(WHITE) end
    return object
end
local function put(object, x, y, w, h)
    object:ClearAllPoints(); object:SetPoint("TOPLEFT", root, "TOPLEFT", x, -y); object:SetSize(math.max(w, 0.001), math.max(h, 0.001))
end

-- Contorno de uma peça (.screen.cfg-edit [data-cfg-key]): outline de 1px tracejado em
-- glow a 85%, afastado .35u da peça, contínuo durante o arrasto; etiqueta em pílula com o nome
-- (texto #10200f sobre glow, .62u em negrito, altura 1.1u, a .5u da esquerda e .6u acima da peça).
local function ghost(id)
    local frame = ghosts[id]
    if frame then return frame end
    frame = CreateFrame("Button", nil, root)
    frame:RegisterForClicks("LeftButtonUp"); frame:EnableMouse(true)
    frame.edges = {}
    for index = 1, 4 do frame.edges[index] = texture(frame, "BORDER", 0, "dash") end
    local tag=CreateFrame("Button",nil,frame)
    frame.tag=tag
    tag:SetFrameLevel(root:GetFrameLevel()+10)
    frame.pill = { texture(tag, "ARTWORK", 0, "disk"), texture(tag, "ARTWORK", 0), texture(tag, "ARTWORK", 0, "disk") }
    frame.name = tag:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.name:SetJustifyH("CENTER"); frame.name:SetJustifyV("MIDDLE"); frame.name:SetWordWrap(false)
    frame.id = id
    frame:SetScript("OnMouseDown", safe(function(self, button)
        if button == "LeftButton" then EditMode.Begin(self.id) end
    end, "edit_mode_drag"))
    frame:SetScript("OnMouseUp", safe(function() EditMode.Finish() end, "edit_mode_drag"))
    frame:SetScript("OnDoubleClick", safe(function(self) EditMode.Restore(self.id) end, "edit_mode_restore"))
    if FIXED[id] then
        frame:EnableMouse(false); tag:EnableMouse(false)
    else
        tag.id=id
        for _,event in ipairs({"OnMouseDown","OnMouseUp","OnDoubleClick"}) do
            tag:SetScript(event,frame:GetScript(event))
        end
    end
    ghosts[id] = frame
    return frame
end

local function place(frame, rect, t, u, px, dragging, used, sw, sh)
    put(frame, rect.left, rect.top, rect.width, rect.height)
    -- Outline: borda interna a .35u da peça, 1px de espessura.
    local gap = .35 * u
    local x, y = rect.left - gap - px, rect.top - gap - px
    local w, h = rect.width + 2 * (gap + px), rect.height + 2 * (gap + px)
    local e = frame.edges
    put(e[1], x, y, w, px); put(e[2], x, y + h - px, w, px)
    put(e[3], x, y + px, px, h - 2 * px); put(e[4], x + w - px, y + px, px, h - 2 * px)
    -- Tracejado de 3px cheio e 3px vazio (período de 6px); sólido durante o arrasto.
    local period = 6 * px
    for index, edge in ipairs(e) do
        local horizontal = index <= 2
        local length = horizontal and w or h - 2 * px
        if dragging then edge:SetTexture(WHITE); edge:SetTexCoord(0, 1, 0, 1)
        else
            local art = ART.dash
            edge:SetTexture(art.path, "REPEAT", "REPEAT", "NEAREST")
            local n = length / period
            if horizontal then edge:SetTexCoord(0, n, 0, 1)
            else edge:SetTexCoord(0, 0, n, 0, 0, 1, n, 1) end
        end
        tint(edge, theme.glow, .85)
    end
    -- Pílula com o nome.
    addon.FontAPI.Apply(frame.name, "editLabel", t.editLabel)
    frame.name:SetShadowOffset(0, 0)
    local r, g, b = rgb(theme.onGlow); frame.name:SetTextColor(r, g, b, 1)
    local spec = addon.Pieces.Get(frame.id)
    local px0, py0 = rect.left + .5 * u, rect.top - .6 * u
    -- Ancorada antes de medir: sem âncora o cliente pode devolver largura 0.
    frame.name:ClearAllPoints(); frame.name:SetPoint("TOPLEFT", root, "TOPLEFT", px0, -py0); frame.name:SetSize(100000, 100)
    frame.name:SetText(FIXED[frame.id] or spec and spec.title or frame.id)
    local textWidth = math.ceil(frame.name:GetUnboundedStringWidth()) + 1
    local height = math.max(1.1 * u, t.editLabel * 1.25)
    local width = math.max(height,textWidth + 2 * .45 * u)
    local label=addon.Pieces.EditLabel(used,px0,py0,width,height,sw,sh,math.max(2*px,.15*u))
    px0,py0=label.left,label.top
    put(frame.tag,px0,py0,width,height)
    put(frame.name,px0,py0,width,height)
    local radius = height / 2
    local left, middle, right = frame.pill[1], frame.pill[2], frame.pill[3]
    put(left, px0, py0, radius, height); left:SetTexCoord(0, .5, 0, 1)
    put(middle, px0 + radius, py0, math.max(0, width - 2 * radius), height)
    put(right, px0 + math.max(radius, width - radius), py0, radius, height); right:SetTexCoord(.5, 1, 0, 1)
    for _, part in ipairs(frame.pill) do tint(part, theme.glow, 1) end
end

-- Grade (.cfg-grid): fios de 1px em branco a 6% a cada 2u, do canto superior esquerdo,
-- e o eixo vertical central de 2px em glow a 45%. Visível o tempo todo no modo de edição; o encaixe
-- ("As peças param alinhadas ao soltar") é que depende de gridSnap.
local function drawGrid(width, height, u, px)
    local lines, index = grid.lines, 0
    local function line(x, y, w, h, hex, alpha)
        index = index + 1
        local object = lines[index]
        if not object then object = texture(root, "BACKGROUND", 0); lines[index] = object end
        put(object, x, y, w, h); tint(object, hex, alpha); object:Show()
    end
    local step = 2 * u
    -- Contagem por índice: somar o passo acumula erro e ganharia um fio a mais na borda.
    for column = 0, math.ceil(width / step - 1e-6) - 1 do line(column * step, 0, px, height, "ffffff", .06) end
    for row = 0, math.ceil(height / step - 1e-6) - 1 do line(0, row * step, width, px, "ffffff", .06) end
    line(width / 2 - px, 0, 2 * px, height, theme.glow, .45)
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
    local u, px = mockupUnit(width, height), pixel(height)
    drawGrid(width, height, u, px)
    -- O bloco protegido é fixo. Apenas lemos a geometria do quadro real.
    for id,module in pairs({actionBars=addon.ActionBarsUI,playerFrame=addon.PlayerFrameUI,targetFrame=addon.TargetFrameUI}) do
        local surface=module.Surface()
        if surface and surface.root:IsVisible() then
            local x,y,w,h=surface.root:GetRect()
            local scale=surface.root:GetEffectiveScale()/UIParent:GetEffectiveScale()
            for _,bar in ipairs({surface.pet or surface.stance,surface.pet and surface.stance}) do
                if x and bar.tab:IsVisible() then
                    local _,low,_,tall=bar.tab:GetRect()
                    if low then h=math.max(h,low+tall-y) end
                end
            end
            if x then rects[id]={left=x*scale,top=height-(y+h)*scale,width=w*scale,height=h*scale} end
        end
    end
    for id, frame in pairs(ghosts) do if not rects[id] then frame:Hide() end end
    local used={}
    -- Carimbo no canto superior direito da janela de Configurações (Book.Layout = WindowLayout.Window), onde ela
    -- estava antes de o modo de edição a fechar.
    local layout = addon.ConfigurationBook.Layout(width, height)
    if layout then
        local cx,cy=layout.x+layout.width-3*layout.uo,layout.top+3*layout.uo
        stamp.Place(root,cx,cy,layout.scale,t.bookStamp,theme.seal,theme.onSeal)
        local radius=(62+2*addon.BookArt.stampTint.pad)*layout.scale*.75
        used[1]={left=cx-radius,top=cy-radius,width=radius*2,height=radius*2}
    end
    local ids={}
    for id in pairs(rects) do ids[#ids+1]=id end
    table.sort(ids)
    for _,id in ipairs(ids) do
        local frame=ghost(id)
        frame:Show()
        place(frame,rects[id],t,u,px,drag and drag.id==id,used,width,height)
    end
end

-- Arrasto: posição de partida, cursor em unidades do UIParent, encaixe e par conforme o capítulo Geral.
local function cursor()
    local x, y
    if cursorSource then x, y = cursorSource() else x, y = GetCursorPosition() end
    local scale = UIParent:GetEffectiveScale()
    return (tonumber(x) or 0) / scale, (tonumber(y) or 0) / scale
end
-- source(): x, y em pixels da tela; nil volta ao cursor real.
function EditMode.SetCursorSource(source)
    cursorSource = type(source) == "function" and source or nil
end
function EditMode.CursorSource() return cursorSource end
-- simulated: sem OnUpdate; o deslocamento vem de EditMode.Move(dx, dy).
function EditMode.Begin(id, simulated)
    if not open or combat() then return end
    local layout = services.Profiles.Pieces()
    local width, height = screen()
    local placed = addon.Pieces.Place(id, width, height, typography(), layout, general())
    if not placed then return end
    local x, y = cursor()
    drag = { id = id, startX = x, startY = y, fromX = placed.x, fromY = placed.y, layout = layout }
    if not simulated then root:SetScript("OnUpdate", addon.Performance.Wrap("EditMode.OnUpdate",safe(function() EditMode.Move() end, "edit_mode_drag"),root)) end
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
        drag.fromX, drag.fromY, dx, dy, { snap = services.Settings.Read("gridSnap"), pair = services.Settings.Read("pairMove"),
            -- Encaixe de .5u do mockup (Math.round(x*2)/2), convertido para unidades de 1% da altura.
            step = .5 * mockupUnit(width, height) / (height / 100) })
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

-- Sem barra e sem véu, como no mockup: a grade, os contornos e o carimbo bastam; Esc sai.
local function build()
    root = CreateFrame("Frame", nil, UIParent)
    root:Hide(); root:SetAllPoints(UIParent); root:SetFrameStrata("FULLSCREEN_DIALOG")
    root:EnableMouse(false); root:EnableKeyboard(true); root:SetPropagateKeyboardInput(true)
    ghosts, grid = {}, { lines = {} }
    stamp = addon.BookStamp.New(root, root:GetFrameLevel() + 20)
    root:SetScript("OnKeyDown", safe(function(_, key)
        root:SetPropagateKeyboardInput(key ~= "ESCAPE")
        if key == "ESCAPE" then EditMode.Close() end
    end, "edit_mode_keys"))
    root:SetScript("OnKeyUp", function() root:SetPropagateKeyboardInput(true) end)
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
        if addon.CenterFade then addon.CenterFade.Suspend("edit",true) end
        root:Show(); root:EnableKeyboard(true); root:SetPropagateKeyboardInput(true)
        EditMode.Refresh()
        -- note('Arraste as peças na tela') do mockup: aviso no carimbo, 2,2 s.
        if quiet then stamp.Hide() else stamp.Show(addon.Text.editStamp, 2.2) end
    end)
    if not ok then
        open = false; if root then root:Hide() end
        if addon.CenterFade then addon.CenterFade.Suspend("edit",false) end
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
    if addon.CenterFade then addon.CenterFade.Suspend("edit",false) end
    if stamp then stamp.Hide() end
    if root then root:SetScript("OnUpdate", nil); root:EnableKeyboard(false); root:Hide() end
end
-- Combate começou: sai salvando e avisa. Fim de combate não reabre nada.
function EditMode.Handle(event)
    if event == "PLAYER_REGEN_DISABLED" and open then
        EditMode.Close()
        addon.Wow.Print(addon.Text.editCombatLeft)
    elseif event == "PLAYER_LEAVING_WORLD" then EditMode.Close() end
end
-- Inspeção (autoteste): raiz, contornos visíveis, fios da grade e o carimbo.
function EditMode.Surface()
    if not root then return nil end
    local list = {}
    for id, frame in pairs(ghosts) do if frame:IsShown() then list[id] = frame end end
    return { root = root, ghosts = list, grid = grid.lines, stamp = stamp and stamp.frame, stampLabel = stamp and stamp.label, shown = open,
        theme = theme and theme.key }
end
