local _, addon = ...
local UI = { ROOT = "NerdWowEconomy" }
addon.EconomyUI = UI
local API, Economy, Kit = addon.EconomyAPI, addon.Economy, addon.Window.Kit
local st = { tab = 1, mode = 1, offset = 0, column = 1, focus = 1, query = "" }
local ui = {}
local TABS = { "Personagem", "Conta" }
local MODES = { "Ouro", "Moedas", "Reputação" }
local KEYS = { "gold", "currencies", "reputations" }
local TITLE, NA = "Personagens e economia", "—"
local PIECE = "economy"
local COPPER_PER_GOLD = 10000
local UTF8 = "[%z\1-\127\194-\244][\128-\191]*"

local function combat() return InCombatLockdown and InCombatLockdown() == true end
local function read(key) return st.settings.Read(key) end
local function speak(value) addon.Window.SpeakFocus(read("orgSpeak"), value) end
local function safe(fn, ...)
    local ok, fault = addon.DiagnosticAPI.Try(fn, ...)
    if not ok then addon.DiagnosticAPI.Record("interface", "economy_window_failed", fault, { stage = "economy" }) end
    return ok
end

function UI.Bounds(width, height)
    local unit = math.min(width, height * 3440 / 1440) / 100
    local cardUnit = math.max(unit, 17)
    local w = math.min(46 * cardUnit + 1.24 * unit, width * .9)
    local h = math.min(30 * cardUnit + 1.24 * unit, 34 * unit, height * .68)
    return { left = width - w - unit * 2.2, top = height - h - unit * 14.8, width = w, height = h }
end

addon.Pieces.Register({ id = PIECE, title = TITLE, chapter = "bag", anchor = "BOTTOMRIGHT",
    bounds = UI.Bounds, area = addon.AccountItemsUI.Area })

function UI.Geometry(width, height, row, textScale, account)
    local pad = math.max(row * .5, 8)
    local header = row * 2.12
    local rowHeight = account and row * 3.15 or header
    local top = header * (account and 2.9 or 1.02)
    local bodyWidth = width - 2 * pad
    return { pad = pad, top = top, row = rowHeight, header = header, w = bodyWidth,
        capacity = math.max(1, math.floor((height - top - pad - (account and header or 0)) / rowHeight)),
        columns = math.max(1, math.min(4, math.floor(bodyWidth / (128 * textScale)) - 1)),
        split = (bodyWidth - pad) * .5 }
end

-- Controles recicláveis das janelas da conta. Cada janela mantém seu próprio foco e conjunto de quadros.
function addon.Window.AccountControls(UI, st, ui, safe, speak, stage)
    local function build()
        if ui.root then return end
        local root = CreateFrame("Frame", UI.ROOT, UIParent)
        root:Hide()
        root:SetAllPoints(UIParent)
        root:SetFrameStrata("HIGH")
        root:SetScript("OnKeyDown", function(self, key) safe(UI.Key, self, key) end)
        if UISpecialFrames then table.insert(UISpecialFrames, UI.ROOT) end
        ui.root = root
        ui.win = addon.Window.New(root, { Piece=stage, Settings = st.settings, Close = function() UI.Toggle(false) end,
            Error = function(fault, stage)
                addon.DiagnosticAPI.Record("interface", stage.."_window_failed", fault, { stage = stage })
            end })
        local body = ui.win.body
        body:EnableMouseWheel(true)
        body:SetScript("OnMouseWheel", function(_, delta) UI.Scroll(-delta * 3) end)
        ui.objects = {}
        local search = CreateFrame("EditBox", nil, body, "InputBoxTemplate")
        search:SetAutoFocus(false)
        search:SetMaxLetters(64)
        search:SetScript("OnTextChanged", function(self, user)
            if user and not combat() then
                st.query, st.offset = self:GetText(), 0
                UI.Refresh()
            end
        end)
        search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        search:SetScript("OnEditFocusGained", function() UI.Refresh() end)
        search:SetScript("OnEditFocusLost", function() if ui.root:IsShown() then UI.Refresh() end end)
        ui.search = search
        root:SetScript("OnHide", function() search:ClearFocus(); ui.win.Hide() end)
    end

    local function object(kind)
        local list = ui.objects[kind]
        if not list then list = {}; ui.objects[kind] = list end
        local index = (ui.used[kind] or 0) + 1
        ui.used[kind] = index
        local o = list[index]
        if o then return o end
        local body = ui.win.body
        if kind == "label" then
            o = Kit.label(body, "OVERLAY")
            o:SetJustifyH("LEFT")
        elseif kind == "panel" then
            o = Kit.roundRect(body, "BACKGROUND", 0, 1)
        elseif kind == "bar" then
            o = Kit.texture(body, "ARTWORK", 0)
        elseif kind == "button" then
            o = CreateFrame("Button", nil, body)
            o.bg = Kit.roundRect(o, "BACKGROUND", 0, 1)
            o.label = Kit.label(o, "OVERLAY")
            o.label:SetJustifyH("CENTER")
            o.icon = o:CreateTexture(nil, "ARTWORK")
            o:SetScript("OnClick", function(self)
                if self.action and not combat() then
                    st.focus = self.index
                    safe(self.action)
                end
            end)
            o:SetScript("OnEnter", function(self)
                if not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                if self.itemLink and GameTooltip.SetHyperlink then GameTooltip:SetHyperlink(self.itemLink) end
                GameTooltip:AddLine(self.description, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            o:SetScript("OnLeave", function(self)
                if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            end)
        end
        list[index] = o
        return o
    end

    local function fit(fs, value, role, width, color)
        local ts = st.typeset
        if ts.line(fs, value, role, color) <= width then return end
        local letters = {}
        for letter in value:gmatch(UTF8) do letters[#letters + 1] = letter end
        local low, high = 0, #letters - 1
        while low < high do
            local mid = math.floor((low + high + 1) / 2)
            if ts.line(fs, table.concat(letters, "", 1, mid) .. "…", role, color) <= width then low = mid
            else high = mid - 1 end
        end
        ts.line(fs, table.concat(letters, "", 1, low) .. "…", role, color)
    end

    local function label(value, x, y, width, role, color)
        local fs = object("label")
        fit(fs, value, role or "winRow", width, color or st.theme.ink)
        Kit.anchor(fs, ui.win.body, x, y)
        return fs
    end

    local function panel(x, y, w, h)
        local bg = object("panel")
        bg.Place(x, y, w, h, st.geometry.pad * .45)
        Kit.card(bg,st.theme)
        bg.SetShown(true)
        return bg
    end

    -- Pintura do kit de um botão: chip, primário, plano ou o padrão (realce do tema). Texturas sem pintura são
    -- brancas (WHITE8X8): nenhum botão aparece antes de passar por aqui.
    local function paint(b, focused)
        if b.accountStyle then Kit.accountPaint(b,st.theme,focused)
        elseif b.primary then b.bg.Color(st.theme.fx2 or st.theme.glow,focused and .95 or .75,st.theme.fx1 or st.theme.glow,.67)
        elseif b.chip then Kit.chip(b.bg,st.theme,b.selected,focused)
        elseif b.flat and not focused then b.bg.Color("ffffff",.015)
        else b.bg.Color(st.theme.fx2 or st.theme.glow,focused and .48 or (b.selected and .2 or .045)) end
    end

    local function button(value, x, y, w, h, action, selected, description, icon)
        local b = object("button")
        if b.accountExtras then for _,part in pairs(b.accountExtras) do part:Hide() end end
        if b.accountPill then b.accountPill.SetShown(false) end
        if b.accountIconBg then b.accountIconBg.SetShown(false) end
        if b.accountBorder then b.accountBorder.SetShown(false) end
        b.accountStyle=nil
        b.accountStar=nil
        b.accountDisabled=nil
        if b.SetEnabled then b:SetEnabled(true) end
        b.objective=nil
        b.itemLink,b.primary,b.flat,b.chip,b.row,b.detail=nil,nil,nil,nil,nil,nil
        if b.track then b.track:Hide(); b.fill:Hide() end
        if b.star then b.star:Hide() end
        b.action, b.description = action, description or value
        b.index = #st.controls + 1
        st.controls[b.index] = b
        b.selected = selected
        -- Pintado na mesma chamada em que aparece (o jogo só desenha depois do script), antes de medir o texto (fit).
        b:Show()
        Kit.anchor(b, ui.win.body, x, y, w, h)
        b.bg.Place(0, 0, w, h, st.geometry.pad * .42)
        paint(b, false)
        local inset = st.geometry.pad * .25
        local textLeft = inset
        b.icon:SetShown(icon ~= nil)
        if icon then
            local size = h * .66
            Kit.symbol(b.icon,icon)
            Kit.anchor(b.icon, b, inset, (h - size) * .5, size, size)
            textLeft = inset * 2 + size
        end
        local textWidth = w - textLeft - inset
        if value=="" or textWidth<=0 then
            b.label:SetText(""); b.label:Hide()
        else
            fit(b.label, value, "winRow", textWidth, st.theme.ink)
            b.label:SetJustifyH(icon and "LEFT" or "CENTER")
            b.label:SetJustifyV("MIDDLE")
            Kit.anchor(b.label, b, textLeft, 0, textWidth, h)
        end
        b:Show()
        return b
    end

    local function paintFocus(announce)
        ui.win.controls=st.controls
        st.focus = math.min(st.focus, #st.controls)
        for index, b in ipairs(st.controls) do
            local focused = index == st.focus and st.keyboard
            paint(b, focused)
            if focused and announce then speak(b.description) end
        end
    end

    return build, object, fit, label, panel, button, paintFocus
end
local build, object, fit, label, panel, button, paintFocus =
    addon.Window.AccountControls(UI, st, ui, safe, speak, PIECE)

local function bar(x, y, w, h, color, alpha)
    local texture = object("bar")
    Kit.anchor(texture, ui.win.body, x, y, math.max(1, w), h)
    texture:SetColorTexture(1, 1, 1, 1)
    Kit.tint(texture, color, alpha)
    texture:Show()
end

local function count(n)
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
    return tostring(n)
end

local function money(copper)
    if copper == nil then return NA end
    local gold = math.floor(math.abs(copper) / COPPER_PER_GOLD)
    return (copper < 0 and "-" or "") .. count(gold) .. " ouro"
end

local function duration(seconds)
    if not seconds then return NA end
    return string.format("%d d %d h %d min", math.floor(seconds / 86400), math.floor(seconds / 3600) % 24,
        math.floor(seconds / 60) % 60)
end

local function currencyText(c)
    local value = count(c.quantity)
    if c.limit > 0 then
        if c.earned then value = value .. " · " .. count(c.earned) end
        value = value .. " / " .. count(c.limit)
    end
    if c.weeklyLimit > 0 then return value .. " · " .. count(c.weekly) .. " / " .. count(c.weeklyLimit) .. " semanal" end
    return value
end

local function native(mode, id)
    if not st.fixture and API.OpenNative(mode, id) then UI.Toggle(false) end
end

local function chart(points, x, y, w, h)
    local low, high
    for _, p in ipairs(points) do
        if p.gold then low, high = math.min(low or p.gold, p.gold), math.max(high or p.gold, p.gold) end
    end
    if not low then label("Histórico indisponível", x, y, w); return end
    local step = w / #points
    local range = math.max(1, high - low)
    for i, p in ipairs(points) do
        local start = x + (i - 1) * step
        bar(start, y + h - 1, step - 3, 1, st.theme.inkSoft, .36)
        if p.gold then
            local height = h * (.25 + .75 * (p.gold - low) / range)
            bar(start, y + h - height, step - 3, height, st.theme.fx4 or st.theme.glow, p.observed and .8 or .35)
        end
    end
end

local function character(data, g)
    local me = data.me
    if not me then label("Dados disponíveis após entrar no personagem.", g.pad, g.top, g.w); return 0 end
    local e = me.economy
    local left, right = g.pad, g.pad * 2 + g.split
    local row, half = g.row, g.split
    local list = {}
    for _, c in pairs(e.currencies or {}) do list[#list + 1] = c end
    table.sort(list, function(a, b)
        if a.inactive ~= b.inactive then return not a.inactive end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    local maxOffset = math.max(0, math.max(6 + #list, 9) - g.capacity)
    st.offset = math.min(st.offset, maxOffset)
    local function line(index, x, draw)
        local indexOnScreen = index - st.offset
        if indexOnScreen < 1 or indexOnScreen > g.capacity then return end
        local y = g.top + (indexOnScreen - 1) * row
        panel(x, y, half, row - 2)
        draw(x + g.pad * .5, y + row * .12, half - g.pad)
    end
    local function text(index, x, value, role, color)
        line(index, x, function(tx, y, w) label(value, tx, y, w, role, color) end)
    end
    text(1, left, me.name .. " · " .. (me.realm or NA), "winCardTitle")
    text(2, left, "Nível " .. (me.level or NA) .. " · " .. (e.race or NA) .. " · " .. (e.className or me.class or NA))
    text(3, left, "Nível de item equipado · " .. (e.itemLevel and string.format("%.1f", e.itemLevel) or NA))
    text(4, left, "Tempo jogado · " .. duration(e.played and e.played.total))
    text(5, left, "Neste nível · " .. duration(e.played and e.played.level))
    line(6, left, function(x, y, width)
        button("Ver todas as moedas", x, y, width, row * .75, function() native("currencies") end,false,nil,"icon_i_ck_cash")
    end)
    for i = math.max(1, st.offset - 5), math.min(#list, st.offset + g.capacity - 6) do
        local c = list[i]
        local value = currencyText(c)
        line(i + 6, left, function(x, y, width)
            button(c.name .. " · " .. value, x, y, width, row * .75,
                function() native("currencies", c.id) end, false, c.name .. ", " .. value, c.icon or "icon_i_ck_cash")
        end)
    end
    local points, delta = Economy.History(e, Economy.Day(data.at))
    text(1, right, "Ouro · " .. money(e.gold), "winCardTitle")
    line(2, right, function(x, y, width)
        local summary = "7 dias · " .. (delta and ((delta > 0 and "+" or "") .. money(delta)) or NA)
        local spoken = { summary }
        for _, point in ipairs(points) do
            local when = date("!%d/%m", point.day * Economy.DAY)
            spoken[#spoken + 1] = when .. ", " .. money(point.gold) .. (point.gold and not point.observed and ", saldo anterior" or "")
        end
        local description = table.concat(spoken, ". ")
        button(summary, x, y, width, row * .75, function() speak(description) end, false, description,"icon_i_ck_cash")
    end)
    line(3, right, function(x, y, width) chart(points, x, y, width, row * .74) end)
    text(4, right, "Bando de Guerra · " .. money(data.warband))
    text(5, right, "Reputações próximas do próximo nível", "winRow", st.theme.inkSoft)
    for i, rep in ipairs({ Economy.Closest(e.reputations) }) do
        local value = rep.label .. " · " .. math.floor(rep.progress / rep.limit * 100 + .5) .. "%"
        line(5 + i, right, function(x, y, width)
            button(rep.name .. " · " .. value, x, y, width, row * .75,
                function() native("reputations", rep.id) end, false, rep.name .. ", " .. value,"icon_i_mm_ach")
            bar(x, y + row * .79, width, 2, st.theme.inkSoft, .25)
            bar(x, y + row * .79, width * rep.progress / rep.limit, 2, st.theme.fx4 or st.theme.glow, .85)
        end)
    end
    line(9, right, function(x, y, width)
        button("Ver todas as reputações", x, y, width, row * .75, function() native("reputations") end,false,nil,"icon_i_mm_ach")
    end)
    return maxOffset
end

local function account(data, g)
    local mode, row = KEYS[st.mode], g.header
    local chars, filtered, total = data.characters, {}, nil
    local query = addon.ItemSearch.Fold(st.query)
    for _, char in ipairs(chars) do
        if char.economy.gold then total = (total or 0) + char.economy.gold end
        local name = table.concat({ char.name, char.realm or "", char.economy.className or char.class or "", char.economy.race or "" }, " ")
        if query == "" or addon.ItemSearch.Fold(name):find(query, 1, true) then filtered[#filtered + 1] = char end
    end
    if mode == "gold" then
        table.sort(filtered, function(a, b)
            local x, y = a.economy.gold or -1, b.economy.gold or -1
            if x ~= y then return x > y end
            if a.name == b.name then return a.guid < b.guid end
            return a.name < b.name
        end)
    end
    local w = g.w / 3
    for i, value in ipairs({ "Ouro da conta · " .. money(total and total + (data.warband or 0)),
        "Bando de Guerra · " .. money(data.warband), "Personagens · " .. #chars }) do
        local x, y = g.pad + (i - 1) * w, row
        panel(x, y, w - 3, row * .8)
        label(value, x + g.pad * .3, y + row * .14, w - g.pad, "winRow")
    end
    local nav = g.w * .5 / #MODES
    for i, name in ipairs(MODES) do
        button(name, g.pad + (i - 1) * nav, row * 1.9, nav - 3, row * .72,
            function() UI.SetMode(i) end, st.mode == i)
    end
    if not st.columns[mode] then st.columns[mode] = Economy.Columns(chars, mode) end
    local cols = st.columns[mode]
    local visibleCols = math.min(g.columns, #cols)
    local maxColumn = math.max(1, #cols - visibleCols + 1)
    st.column = math.min(st.column, maxColumn)
    st.maxColumn = maxColumn
    if maxColumn > 1 then
        local x, y = g.pad + g.w * .52, row * 1.9
        button("‹", x, y, row, row * .72, function() UI.Column(-1) end, false, "Colunas anteriores")
        label(st.column .. "–" .. (st.column + visibleCols - 1) .. " / " .. #cols, x + row * 1.1, y + row * .08, g.w * .2)
        button("›", g.pad + g.w - row, y, row, row * .72, function() UI.Column(1) end, false, "Próximas colunas")
    end
    local nameW = g.w * .38
    local colW = (g.w - nameW) / math.max(visibleCols, 1)
    label("Personagem", g.pad, g.top, nameW, "winRow", st.theme.inkSoft)
    local y = g.top
    for n = 1, visibleCols do
        local col = cols[st.column + n - 1]
        local x = g.pad + nameW + (n - 1) * colW
        if col.id then
            button(col.name, x, y, colW - 3, row * .7, function() native(mode, col.id) end)
        else label(col.name, x, y, colW, "winRow", st.theme.inkSoft) end
    end
    local capacity = g.capacity
    local maxOffset = math.max(0, #filtered - capacity)
    st.offset = math.min(st.offset, maxOffset)
    if #filtered == 0 or #cols == 0 then
        label(#filtered == 0 and "Nenhum personagem encontrado." or "Sem dados por personagem.", g.pad, y + row, g.w)
    end
    row = g.row
    for i = 1, math.min(capacity, #filtered - st.offset) do
        local char = filtered[st.offset + i]
        local e = char.economy
        y = g.top + g.header + row * (i - 1)
        panel(g.pad, y, g.w, row - 2)
        local at = e.seen or char.updated
        local stale = at and data.at - at >= Economy.STALE
        local detail = stale and ("Visto em " .. date("%d/%m/%Y", at)) or table.concat({ char.realm or NA,
            e.className or char.class or NA, tostring(char.level or NA) }, " · ")
        local values = { char.name, detail }
        local strings = {}
        for n = 1, visibleCols do
            local col = cols[st.column + n - 1]
            local value = mode == "gold" and e.gold or (e[mode] or {})[col.id]
            local score = Economy.Score(mode, value)
            local best = score and score == col.best
            local text = NA
            if mode == "gold" then text = money(value)
            elseif value then text = mode == "currencies" and count(value.quantity) or value.label end
            if best then text = "• " .. text end
            strings[n] = text
            values[#values + 1] = col.name .. " " .. text .. (best and ", maior valor" or "")
        end
        button(char.name, g.pad + 2, y, nameW - 4, row * .52, function()
            speak(table.concat(values, ". "),"icon_n_user")
        end, char.guid == data.current, table.concat(values, ". "))
        label(detail, g.pad + 4, y + row * .52, nameW - 8, "winStatNote", st.theme.inkSoft)
        for n, value in ipairs(strings) do
            local x = g.pad + nameW + (n - 1) * colW
            label(value, x, y + row * .18, colW - 4)
            if mode == "reputations" then
                local rep = e.reputations and e.reputations[cols[st.column + n - 1].id]
                if rep and rep.limit > 0 then
                    bar(x, y + row * .77, colW - g.pad, 2, st.theme.inkSoft, .25)
                    bar(x, y + row * .77, (colW - g.pad) * rep.progress / rep.limit, 2, st.theme.fx4 or st.theme.glow, .85)
                end
            end
        end
    end
    return maxOffset
end

-- Só depois do leiaute (UI.Layout define geometria e dados) e com a janela aberta. Na 0.46.0, UI.SetMode chamava
-- render() com a janela fechada e sem leiaute: "EconomyWindow.lua:434: attempt to index local 'g'".
local function render()
    if not st.geometry or not st.data or not ui.root or not ui.root:IsShown() then return end
    ui.used = {}
    st.controls = {}
    local g = st.geometry
    local height = g.header * .72
    local tabWidth = math.min(g.w / 2, g.header * 4)
    Kit.tab(ui.win,g.pad+(st.tab-1)*tabWidth,g.pad*.35,tabWidth-3,height,st.theme,read("reduceMotion")~=true)
    ui.win.Total(st.tab==2 and #st.data.characters.." personagens" or st.data.me and st.data.me.name or "Personagem")
    for i, name in ipairs(TABS) do
        button(name, g.pad + (i - 1) * tabWidth, g.pad * .35, tabWidth - 3, height, function()
            UI.SetTab(i)
        end, st.tab == i, name .. (st.tab == i and ", aba selecionada" or ", aba"))
    end
    ui.search:SetShown(st.tab == 2)
    if st.tab == 2 then
        local sw = math.min(g.w * .33, g.header * 6)
        local x = g.pad + g.w - sw
        st.typeset.font(ui.search, "winRow", st.theme.ink)
        Kit.search(ui.search,ui.win,x,g.pad*.35,sw,height,st.theme)
        if st.query == "" and not ui.search:HasFocus() then
            label("Buscar personagem", x + height, g.pad * .45, sw - height, "winStatNote", st.theme.inkSoft)
        end
    end
    st.maxOffset = (st.tab == 1 and character or account)(st.data, g) or 0
    for kind, list in pairs(ui.objects) do
        for i = (ui.used[kind] or 0) + 1, #list do
            if kind == "panel" then list[i].SetShown(false) else list[i]:Hide() end
        end
    end
    paintFocus(false)
end

function UI.Refresh() safe(render) end

function UI.Layout()
    if combat() or not ui.root or not ui.root:IsShown() then return end
    local d = addon.DiagnosticAPI.Dimensions(UIParent)
    local size = read("textSize")
    local sizes = addon.FontAPI.Scale(size)
    local placed = addon.Pieces.Place(PIECE, d.viewportWidth, d.viewportHeight, sizes,
        st.pieces and st.pieces() or {}, { scale = read("interfaceScale"), alpha = read("pieceAlpha") })
    if not placed then return end
    local k = placed.scale
    ui.root:SetScale(k)
    ui.root:SetAlpha(placed.alpha or 1)
    local L = addon.WindowLayout.Window(d.viewportWidth / k, d.viewportHeight / k)
    L.x, L.top, L.width, L.height = placed.left / k, placed.top / k, placed.width / k, placed.height / k
    local faction = addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))
    st.theme = addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(), { faction = faction }, addon.DialogueThemes.Fixed(st.settings.Get()))
    st.typeset = Kit.Typesetter(function() return sizes end)
    local layout = ui.win.Render({ layout = L, theme = st.theme, sizes = sizes, ["type"] = st.typeset, title = TITLE,subtitle="Ouro, moedas e reputação" })
    ui.win.SetMotion(read("reduceMotion") ~= true, read("fairyDust") ~= false)
    st.geometry = UI.Geometry(layout.innerWidth, layout.bodyHeight, sizes.winRow, size / 100, st.tab == 2)
    st.data = st.fixture or API.Data(st.tab == 2)
    st.columns = {}
    render()
end

function UI.SetTab(tab)
    if combat() or not TABS[tab] then return end
    if ui.search then ui.search:ClearFocus() end
    st.tab, st.offset, st.focus = tab, 0, tab
    safe(UI.Layout)
    if st.controls then paintFocus(true) end
end

function UI.SetMode(mode)
    if combat() or not MODES[mode] then return end
    st.mode, st.column, st.offset = mode, 1, 0
    render()
end

function UI.Scroll(delta)
    if combat() or not st.maxOffset then return end
    local offset = math.max(0, math.min(st.maxOffset, st.offset + delta))
    if offset ~= st.offset then st.offset = offset; render() end
end

function UI.Column(delta)
    if not st.maxColumn then return end
    st.column = math.max(1, math.min(st.maxColumn, st.column + delta))
    render()
end

function UI.Key(self, key)
    if combat() or not st.geometry or not st.controls then return end
    local handled = true
    st.keyboard = true
    if key == "ESCAPE" then UI.Toggle(false)
    elseif key == "LEFT" or key == "RIGHT" then
        if st.focus <= #TABS then UI.SetTab(3 - st.tab)
        elseif st.tab == 2 and st.focus <= #TABS + #MODES then
            local mode = (st.focus - #TABS - 1 + (key == "LEFT" and -1 or 1)) % #MODES + 1
            st.focus = #TABS + mode
            UI.SetMode(mode)
        elseif st.tab == 2 then UI.Column(key == "LEFT" and -1 or 1)
        else handled = false end
    elseif key == "TAB" then
        local step = IsShiftKeyDown and IsShiftKeyDown() and -1 or 1
        st.focus = (st.focus - 1 + step) % #st.controls + 1
    elseif key == "/" and st.tab == 2 then ui.search:SetFocus()
    elseif key == "UP" or key == "DOWN" or key == "PAGEUP" or key == "PAGEDOWN" then
        local step = (key == "UP" or key == "PAGEUP") and -1 or 1
        UI.Scroll(step * ((key == "PAGEUP" or key == "PAGEDOWN") and st.geometry.capacity or 1))
    elseif key == "ENTER" or key == "SPACE" then
        local b = st.controls[st.focus]
        if b then b.action() end
    else handled = false end
    if handled and self:IsShown() then paintFocus(true) end
    self:SetPropagateKeyboardInput(not handled)
end

function UI.Toggle(force)
    if not st.settings or not CreateFrame then return false end
    local open = force
    if open == nil then open = not (ui.root and ui.root:IsShown()) end
    if open then
        if combat() then return false end
        build()
        st.keyboard, st.focus = false, st.tab
        ui.root:Show()
        ui.win.Show()
        ui.root:EnableKeyboard(true)
        ui.root:SetPropagateKeyboardInput(true)
        if not safe(UI.Layout) then
            addon.FontAPI.Watch(function()
                addon.FontAPI.Watch(nil, PIECE)
                safe(UI.Layout)
            end, PIECE)
        end
    elseif ui.root then
        ui.root:Hide()
        ui.win.Hide()
    end
    return true
end

function UI.Initialize(settings, options)
    st.settings, st.pieces = settings, options.Pieces
    API.Listen(function() safe(UI.Layout) end)
    settings.Subscribe(function(keys)
        for _, key in ipairs(keys) do
            if key == "theme" or key == "themeAuto" or key == "textSize" or key == "interfaceScale" or key == "pieceAlpha"
                or key == "pieces" or key == "profile" or key == "reduceMotion" or key == "fairyDust" then
                safe(UI.Layout)
                return
            end
        end
    end)
    if not rawget(_G, "CreateFrame") or not rawget(_G, "C_CurrencyInfo") then return end
    local events = CreateFrame("Frame")
    for _, name in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do
        events:RegisterEvent(name)
    end
    events:SetScript("OnEvent", function(_, name)
        if not ui.root or not ui.root:IsShown() then return end
        if name == "PLAYER_REGEN_DISABLED" then ui.root:EnableKeyboard(false)
        else
            if name == "PLAYER_REGEN_ENABLED" then
                ui.root:EnableKeyboard(true)
                ui.root:SetPropagateKeyboardInput(true)
            end
            safe(UI.Layout)
        end
    end)
end

function UI.UseFixture(data)
    if data then
        if not st.fixture then
            st.beforeFixture = { query = st.query, tab = st.tab, mode = st.mode, offset = st.offset, column = st.column }
        end
        st.query, st.tab, st.mode, st.offset, st.column = "", 1, 1, 0, 1
    elseif st.beforeFixture then
        for key, value in pairs(st.beforeFixture) do st[key] = value end
        st.beforeFixture = nil
    end
    st.fixture = data
    if ui.search then ui.search:SetText(st.query) end
end

function UI.Surface()
    if not ui.root then return {} end
    local parts = ui.win.Parts()
    return { root = ui.root, frame = parts.frame, window = parts, tab = st.tab, mode = st.mode,
        geometry = st.geometry, theme = st.theme and st.theme.key, data = st.data }
end

BINDING_NAME_NERDWOW_ECONOMY = "Personagens e economia"
function NerdWow_ToggleEconomy() return UI.Toggle() end
