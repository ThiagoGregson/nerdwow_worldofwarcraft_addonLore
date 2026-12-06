local _, addon = ...
-- Pergaminho de comércio ao lado da cena (estilo padrão), dentro da ConversationView: a loja na coluna da esquerda e
-- a bolsa (BagView) na da direita, com varetas e divisória. Ações só pelas funções oficiais do MerchantAPI e do
-- BagAPI; nenhuma escrita no MerchantFrame da Blizzard.
local View = {}
addon.MerchantView = View
local ART = { paperAtlas = "QuestBG-Parchment", unknownItem = "Interface\\Icons\\INV_Misc_QuestionMark",
    circle = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
    coins = { "Interface\\MoneyFrame\\UI-GoldIcon", "Interface\\MoneyFrame\\UI-SilverIcon", "Interface\\MoneyFrame\\UI-CopperIcon" } }
-- Cores de qualidade legíveis sobre o papel claro.
-- Tinta e linhas do papel são tokens comuns aos seis temas (Temas.md); o que muda por tema
-- (papel, varetas, selo) é re-tingido a cada Place.
local SHARED = addon.DialogueThemes.Resolve()
local RED, INK, MUTED, LINE = SHARED.paperAlert, SHARED.paperInk, SHARED.paperInkMuted, SHARED.paperLine
local function rgb(hex)
    return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end
local function texture(parent, layer) return parent:CreateTexture(nil, layer or "BACKGROUND") end
local function solid(parent, hex, alpha, layer)
    local t = texture(parent, layer); local r, g, b = rgb(hex); t:SetColorTexture(r, g, b, alpha or 1); return t
end
local function icon(value) return "|T" .. tostring(value) .. ":0:0:2:0|t" end
local function circle(parent, hex, alpha)
    local t = texture(parent, "ARTWORK"); t:SetTexture(ART.circle)
    local r, g, b = rgb(hex); t:SetVertexColor(r, g, b, alpha or 1); return t
end
local function gradient(parent, orientation, from, to)
    local t = solid(parent, "ffffff")
    t:SetGradient(orientation, CreateColor(unpack(from)), CreateColor(unpack(to)))
    return t
end
-- Vareta de madeira com ponteiras, a mesma da missão (QuestView).
local function rod(parent)
    local r = CreateFrame("Frame", nil, parent)
    r.wood = solid(r, "ffffff"); r.wood:SetAllPoints()
    r.highlight = solid(r, "ffffff", .5, "ARTWORK"); r.highlight:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -3)
    r.highlight:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -3)
    r.bottom = solid(r, "ffffff", .65, "ARTWORK"); r.bottom:SetPoint("BOTTOMLEFT"); r.bottom:SetPoint("BOTTOMRIGHT")
    r.caps = {}
    for side = 1, 2 do r.caps[side] = { circle(r, "ffffff"), circle(r, "ffffff"), circle(r, SHARED.rodShine, .6) } end
    return r
end
local function tint(object, hex, alpha) local r, g, b = rgb(hex); object:SetColorTexture(r, g, b, alpha) end
local function vertex(object, hex, alpha) local r, g, b = rgb(hex); object:SetVertexColor(r, g, b, alpha) end
-- Cores da vareta pelo tema (madeira em degradê do escuro ao claro, ponteira no secundário).
local function paintRod(r, theme)
    local dr, dg, db = rgb(theme.rodDark); local wr, wg, wb = rgb(theme.rod)
    r.wood:SetGradient("VERTICAL", CreateColor(dr, dg, db, 1), CreateColor(wr, wg, wb, 1))
    tint(r.highlight, theme.rodLight, .5); tint(r.bottom, theme.rodDark, .65)
    for _, cap in ipairs(r.caps) do
        vertex(cap[1], theme.rodDark, 1); vertex(cap[2], theme.secondary, 1); vertex(cap[3], theme.rodShine, .6)
    end
end
-- Dinheiro, moedas e itens de custo em uma linha com ícones do jogo.
local function price(cost)
    local parts = {}
    if cost.money and cost.money > 0 then
        local gold, silver, copper = addon.MerchantPresentation.Coins(cost.money)
        for index, value in ipairs({ gold, silver, copper }) do
            if value > 0 then parts[#parts + 1] = tostring(value) .. icon(ART.coins[index]) end
        end
    end
    for _, list in ipairs({ cost.currencies or {}, cost.items or {} }) do
        for _, entry in ipairs(list) do
            parts[#parts + 1] = tostring(entry.amount) .. (entry.icon and icon(entry.icon) or " " .. (entry.name or ""))
        end
    end
    if #parts == 0 then return "0" .. icon(ART.coins[3]) end
    return table.concat(parts, " ")
end
local function withIcons(item, cost)
    -- O custo projetado guarda só IDs; os ícones vêm do item lido.
    for _, list in ipairs({ cost.currencies or {}, cost.items or {} }) do
        for _, entry in ipairs(list) do
            for _, source in ipairs(item.costs or {}) do
                if source.currencyID == entry.currencyID and source.itemID == entry.itemID then entry.icon = source.icon end
            end
        end
    end
    return cost
end

function View.Paper(dock)
    dock:EnableMouse(true)
    local base = solid(dock, SHARED.paper); base:SetAllPoints()
    local grain = texture(dock)
    if type(C_Texture) == "table" and type(C_Texture.GetAtlasInfo) == "function" and C_Texture.GetAtlasInfo(ART.paperAtlas) then
        grain:SetAtlas(ART.paperAtlas); grain:SetAllPoints(); grain:SetAlpha(.48)
    end
    local shadeLeft, shadeRight = solid(dock, "ffffff"), solid(dock, "ffffff")
    local ornaments = CreateFrame("Frame", nil, dock); ornaments:SetAllPoints(dock); ornaments:EnableMouse(false)
    ornaments:SetFrameLevel(dock:GetFrameLevel() + 40)
    local rods = { rod(ornaments), rod(ornaments) }
    -- theme: tokens do tema resolvido; ausente vale o Neutro.
    -- alpha: opacidade das peças, só no fundo do papel (texto e varetas continuam inteiros).
    return function(width, height, s, theme, alpha)
        theme = theme or SHARED
        alpha = alpha or 1
        tint(base, theme.paper, alpha); grain:SetAlpha(.48 * alpha)
        local lr, lg, lb = rgb(theme.paperLine)
        lr, lg, lb = lr * .75, lg * .75, lb * .75
        shadeLeft:SetGradient("HORIZONTAL", CreateColor(lr, lg, lb, .42), CreateColor(lr, lg, lb, 0))
        shadeRight:SetGradient("HORIZONTAL", CreateColor(lr, lg, lb, 0), CreateColor(lr, lg, lb, .42))
        shadeLeft:SetPoint("TOPLEFT", dock); shadeLeft:SetSize(24 * s, height)
        shadeRight:SetPoint("TOPRIGHT", dock); shadeRight:SetSize(24 * s, height)
        for index, wood in ipairs(rods) do
            paintRod(wood, theme)
            wood:SetSize(width + 20 * s, 19 * s); wood:ClearAllPoints()
            if index == 1 then wood:SetPoint("TOPLEFT", dock, "TOPLEFT", -10 * s, 8 * s)
            else wood:SetPoint("BOTTOMLEFT", dock, "BOTTOMLEFT", -10 * s, -8 * s) end
            wood.highlight:SetHeight(3 * s); wood.bottom:SetHeight(3 * s)
            for side, cap in ipairs(wood.caps) do
                cap[1]:ClearAllPoints(); cap[1]:SetPoint(side == 1 and "LEFT" or "RIGHT", wood, side == 1 and "LEFT" or "RIGHT", 0, 0)
                cap[1]:SetSize(25 * s, 25 * s)
                cap[2]:ClearAllPoints(); cap[2]:SetPoint("CENTER", cap[1], "CENTER", 0, 0); cap[2]:SetSize(19 * s, 19 * s)
                cap[3]:ClearAllPoints(); cap[3]:SetPoint("TOPLEFT", cap[2], "TOPLEFT", 3 * s, -2 * s); cap[3]:SetSize(8 * s, 5 * s)
            end
        end
    end
end

View.Price = price
View.Seal = function(theme) return theme and theme.seal or SHARED.seal end

function View.New(parent, options)
    local m = {}
    local model, merchant, layout, t, state, panel, notice, merchantKey
    local active = false
    local rows, chips, labels = {}, {}, {}
    local Presentation = addon.MerchantPresentation
    local actions = options.Actions or addon.MerchantAPI
    -- Pergaminho único (dock) com as duas colunas; a loja é `root`, a bolsa é a BagView.
    local dock = CreateFrame("Frame", nil, parent); dock:Hide(); dock:EnableMouse(true)
    local placePaper = View.Paper(dock)
    local root = CreateFrame("Frame", nil, dock); root:EnableMouse(true)
    local divider = { line1 = solid(dock, LINE, .5, "ARTWORK"), line2 = solid(dock, LINE, .5, "ARTWORK"),
        diamond = solid(dock, LINE, .7, "OVERLAY"), center = solid(dock, SHARED.paper, 1, "OVERLAY") }
    divider.diamond:SetRotation(math.pi / 4); divider.center:SetRotation(math.pi / 4)
    local function label(owner, layer)
        local object = owner:CreateFontString(nil, layer or "OVERLAY", "GameFontNormal")
        object:SetJustifyH("LEFT"); object:SetJustifyV("TOP"); object:SetWordWrap(true); object:SetNonSpaceWrap(true)
        return object
    end
    local function font(object, role, size, hex, alpha)
        options.Font(object, role, size)
        object:SetShadowOffset(0, 0)
        local r, g, b = rgb(hex or INK); object:SetTextColor(r, g, b, alpha or 1)
    end
    local kicker, name, title = label(root), label(root), label(root)
    local rule = solid(root, LINE, .5, "ARTWORK")
    local function textButton(owner)
        local b = CreateFrame("Button", nil, owner); b:RegisterForClicks("LeftButtonUp")
        b.fill = solid(b, LINE, 0); b.fill:SetAllPoints()
        b.line = solid(b, LINE, 0, "ARTWORK"); b.line:SetPoint("BOTTOMLEFT"); b.line:SetPoint("BOTTOMRIGHT")
        b.label = label(b); b.label:SetJustifyH("CENTER"); b.label:SetWordWrap(false)
        return b
    end
    local tabs = { buy = textButton(root), buyback = textButton(root) }
    local search = CreateFrame("EditBox", nil, root)
    search:SetAutoFocus(false); search:SetMultiLine(false); search:EnableMouse(true); search:SetMaxLetters(64)
    search.line = solid(search, LINE, .5); search.line:SetPoint("BOTTOMLEFT"); search.line:SetPoint("BOTTOMRIGHT")
    search.placeholder = label(search); search.placeholder:SetWordWrap(false)
    local usable = textButton(root)
    usable.box = solid(usable, LINE, .6, "ARTWORK"); usable.mark = solid(usable, LINE, 1, "OVERLAY")
    for _, key in ipairs(Presentation.CATEGORIES) do chips[key] = textButton(root) end
    local scroll = CreateFrame("ScrollFrame", nil, root); scroll:EnableMouseWheel(true); scroll:EnableMouse(true)
    if type(scroll.SetClipsChildren) == "function" then scroll:SetClipsChildren(true) end
    local child = CreateFrame("Frame", nil, scroll); scroll:SetScrollChild(child)
    local empty = label(child)
    local band = CreateFrame("Frame", nil, root); band:EnableMouse(false)
    local more = label(band); more:SetWordWrap(false)
    local footer = CreateFrame("Frame", nil, root)
    footer:SetFrameLevel(scroll:GetFrameLevel() + 3); band:SetFrameLevel(scroll:GetFrameLevel() + 3)
    local footerTint = solid(footer, SHARED.paperFooter, .93); footerTint:SetAllPoints()
    local footerRule = solid(footer, SHARED.paperRule, .25, "ARTWORK"); footerRule:SetPoint("TOPLEFT"); footerRule:SetPoint("TOPRIGHT")
    local purse, durability, note, recorded = label(footer), label(footer), label(footer), label(footer)
    local repair, guild = textButton(footer), textButton(footer)
    -- Painel de quantidade e confirmação, sobre a lista.
    local box = CreateFrame("Frame", nil, root); box:Hide(); box:EnableMouse(true)
    box:SetFrameLevel(footer:GetFrameLevel() + 4)
    -- Coluna da bolsa e varetas por cima das duas colunas.
    local bag
    bag = addon.BagView.New(dock, { Font = options.Font, Width = options.Width, Height = options.Height, Safe = options.Safe,
        Actions = options.BagActions, Price = price,
        Changed = function() if model then model.junkOpen = bag.IsPanelOpen() end; if options.HintChanged then options.HintChanged() end end })
    local boxTint = solid(box, SHARED.paperBox, 1); boxTint:SetAllPoints()
    local boxRule = solid(box, LINE, .55, "ARTWORK"); boxRule:SetPoint("TOPLEFT"); boxRule:SetPoint("TOPRIGHT")
    local boxKicker, boxName, boxValue, boxLimit, boxTotal = label(box), label(box), label(box), label(box), label(box)
    local minus, plus, cancel, confirm = textButton(box), textButton(box), textButton(box), textButton(box)

    local function safe(fn, stage) return options.Safe(fn, stage) end
    local function hintChanged() if options.HintChanged then options.HintChanged() end end
    local function measure(object, value, role, size, width)
        return options.Height(object, value, role, size, width)
    end
    local function money() return merchant and merchant.money end
    local function closePanel()
        if not panel then return false end
        panel = nil; box:Hide()
        if model then model.quantityOpen = false end
        hintChanged()
        return true
    end
    local layoutAll
    local function openPanel(item, confirmOnly)
        local projection = Presentation.Quantity(item, money(), item.stack)
        if not projection.valid then return end
        panel = { index = item.index, value = projection.quantity, confirmOnly = confirmOnly }
        if model then model.quantityOpen = true end
        layoutAll(); hintChanged()
    end
    local function panelItem() return panel and addon.Merchant.Find(merchant, panel.index) end
    local function buyRow(row, ask)
        if row.buyback then actions.Buyback(row.index); return end
        local item = row.item
        if row.soldOut or not row.affordable then return end
        if ask and row.multiple then openPanel(item, false); return end
        if addon.Merchant.NeedsConfirmation(item, item.stack) then openPanel(item, true); return end
        actions.Buy(item.index)
    end
    local function confirmPanel()
        local item = panelItem()
        if not item then return closePanel() end
        local projection = Presentation.Quantity(item, money(), panel.value)
        if not projection.valid then return true end
        closePanel()
        if projection.quantity == item.stack then actions.Buy(item.index) else actions.Buy(item.index, projection.quantity) end
        return true
    end
    local function step(direction)
        local item = panelItem()
        if not item then closePanel(); return end
        panel.value = Presentation.Quantity(item, money(), panel.value + direction * item.stack).quantity
        layoutAll()
    end
    minus:SetScript("OnClick", safe(function() step(-1) end, "merchant_quantity"))
    plus:SetScript("OnClick", safe(function() step(1) end, "merchant_quantity"))
    cancel:SetScript("OnClick", safe(function() closePanel() end, "merchant_quantity"))
    confirm:SetScript("OnClick", safe(function() confirmPanel() end, "merchant_buy"))
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", safe(function(_, delta) if panel and not panel.confirmOnly then step(delta > 0 and 1 or -1) end end, "merchant_quantity"))
    tabs.buy:SetScript("OnClick", safe(function() state.tab = "buy"; closePanel(); scroll:SetVerticalScroll(0); layoutAll() end, "merchant_tab"))
    tabs.buyback:SetScript("OnClick", safe(function() state.tab = "buyback"; closePanel(); scroll:SetVerticalScroll(0); layoutAll() end, "merchant_tab"))
    usable:SetScript("OnClick", safe(function() state.usable = not state.usable; scroll:SetVerticalScroll(0); layoutAll() end, "merchant_filter"))
    for key, chip in pairs(chips) do
        chip:SetScript("OnClick", safe(function() state.category = key; scroll:SetVerticalScroll(0); layoutAll() end, "merchant_filter"))
    end
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnTextChanged", safe(function(self, userInput)
        if not userInput or not state then return end
        state.search = self:GetText() or ""
        scroll:SetVerticalScroll(0); layoutAll()
    end, "merchant_search"))
    repair:SetScript("OnClick", safe(function() actions.Repair(false) end, "merchant_repair"))
    guild:SetScript("OnClick", safe(function() actions.Repair(true) end, "merchant_repair"))
    local function scrollHint()
        local range = scroll:GetVerticalScrollRange()
        more:SetText(range > 1 and (scroll:GetVerticalScroll() < range - 1 and addon.Text.cinemaMore or addon.Text.cinemaPrevious) or "")
    end
    scroll:SetScript("OnMouseWheel", safe(function(_, delta)
        if not active then return end
        scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll() - delta * 42 * layout.scale)))
        scrollHint()
    end, "merchant_scroll"))
    local function row(index)
        if rows[index] then return rows[index] end
        local b = CreateFrame("Button", nil, child); b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.light = solid(b, LINE, 0); b.light:SetAllPoints()
        b.icon = texture(b, "ARTWORK"); b.name = label(b); b.sub = label(b); b.price = label(b)
        b.price:SetJustifyH("RIGHT"); b.price:SetWordWrap(false)
        b:SetScript("OnClick", safe(function()
            if not b.row or not active then return end
            buyRow(b.row, actions.ShiftDown() == true)
        end, "merchant_buy"))
        b:SetScript("OnEnter", safe(function()
            b.light:SetAlpha(.08)
            if b.row then actions.ShowTooltip(b, b.row.index, b.row.buyback) end
        end, "merchant_tooltip"))
        b:SetScript("OnLeave", safe(function() b.light:SetAlpha(0); actions.HideTooltip(b) end, "merchant_tooltip"))
        rows[index] = b
        return b
    end
    local function styleButton(b, caption, selected, role, size, width, height)
        font(b.label, role or "heading", size or t.heading, selected and INK or MUTED)
        b.label:SetText(caption); b.label:ClearAllPoints(); b.label:SetAllPoints(b)
        b:SetSize(width, height)
        b.line:SetHeight(math.max(1, 2 * layout.scale)); b.line:SetAlpha(selected and .8 or 0)
        b.fill:SetAlpha(0)
        b:Show()
    end
    local function chipButton(b, caption, selected, height)
        font(b.label, "note", t.note, selected and SHARED.onSeal or INK)
        b.label:SetText(caption)
        local width = math.ceil(options.Width(caption, "note", t.note) + 18 * layout.scale)
        b:SetSize(width, height); b.label:ClearAllPoints(); b.label:SetAllPoints(b)
        b.fill:SetAlpha(selected and .78 or .1); b.line:SetAlpha(0)
        b:Show()
        return width
    end

    local function layoutHead(c)
        local s, u, width, inner, left, seal = c.s, c.u, c.width, c.inner, c.left, c.seal
        local y = 22 * s
        local function place(object, value, role, size, hex, x, w)
            font(object, role, size, hex)
            object:ClearAllPoints(); object:SetPoint("TOPLEFT", root, "TOPLEFT", x or left, -y)
            local height = measure(object, value, role, size, w or inner)
            object:SetShadowOffset(0, 0)
            return height
        end
        local where = model.location and model.location.zone
        y = y + place(kicker, addon.Text.merchantKicker .. (where and " · " .. where or ""), "caption", t.caption, seal) + 2 * s
        y = y + place(name, model.npc and model.npc.name or addon.Text.cinemaUnknownNPC, "title", t.title, SHARED.paperInkStrong)
        if model.npc and model.npc.title then
            title:Show(); y = y + place(title, model.npc.title, "caption", t.caption, MUTED)
        else title:SetText(""); title:Hide() end
        y = y + 8 * s
        rule:ClearAllPoints(); rule:SetPoint("TOPLEFT", root, "TOPLEFT", left, -y); rule:SetSize(inner, math.max(1, s))
        y = y + 10 * s
        -- Abas
        local counts = Presentation.Counts(merchant, state)
        -- Abas medidas pelo texto: nunca cortadas; se não couberem lado a lado, ficam uma abaixo da outra.
        local tabHeight = math.ceil(t.heading * 1.9 + 6 * s)
        local buyCaption = addon.Text.merchantBuy .. "  " .. counts.buy
        local backCaption = addon.Text.merchantBuyback .. "  " .. counts.buyback
        local buyWidth = math.ceil(options.Width(buyCaption, "heading", t.heading) + c.em * 1.4)
        local backWidth = math.ceil(options.Width(backCaption, "heading", t.heading) + c.em * 1.4)
        local stacked = buyWidth + backWidth + 4 * s > inner
        styleButton(tabs.buy, buyCaption, state.tab == "buy", "heading", t.heading, math.min(inner, buyWidth), tabHeight)
        styleButton(tabs.buyback, backCaption, state.tab == "buyback", "heading", t.heading, math.min(inner, backWidth), tabHeight)
        tabs.buy:ClearAllPoints(); tabs.buy:SetPoint("TOPLEFT", root, "TOPLEFT", left, -y)
        tabs.buyback:ClearAllPoints()
        if stacked then
            y = y + tabHeight + 2 * s
            tabs.buyback:SetPoint("TOPLEFT", root, "TOPLEFT", left, -y)
        else tabs.buyback:SetPoint("TOPLEFT", root, "TOPLEFT", left + buyWidth + 4 * s, -y) end
        y = y + tabHeight + 8 * s
        -- Busca e filtros
        local fieldHeight = math.ceil(t.body * 1.7 + 4 * s)
        local buying = state.tab == "buy"
        local searchWidth = buying and math.floor(inner * .5) or inner
        font(search, "body", t.body, INK)
        search:ClearAllPoints(); search:SetPoint("TOPLEFT", root, "TOPLEFT", left, -y); search:SetSize(searchWidth, fieldHeight)
        search.line:SetHeight(math.max(1, s))
        if not search:HasFocus() and (search:GetText() or "") ~= state.search then search:SetText(state.search) end
        font(search.placeholder, "italic", t.italic, MUTED, .7)
        search.placeholder:SetText(state.search == "" and addon.Text.merchantSearch or "")
        search.placeholder:ClearAllPoints(); search.placeholder:SetPoint("LEFT", search, "LEFT", 0, 0)
        search.placeholder:SetSize(searchWidth, fieldHeight)
        if buying then
            usable:Show(); usable:ClearAllPoints(); usable:SetPoint("TOPLEFT", root, "TOPLEFT", left + searchWidth + 12 * s, -y)
            local boxSize = math.ceil(t.note * .9)
            usable:SetSize(inner - searchWidth - 12 * s, fieldHeight)
            usable.box:ClearAllPoints(); usable.box:SetPoint("LEFT", usable, "LEFT", 0, 0); usable.box:SetSize(boxSize, boxSize)
            usable.mark:ClearAllPoints(); usable.mark:SetPoint("CENTER", usable.box, "CENTER", 0, 0)
            usable.mark:SetSize(boxSize * .55, boxSize * .55); usable.mark:SetAlpha(state.usable and 1 or 0)
            usable.box:SetAlpha(.6)
            font(usable.label, "note", t.note, INK); usable.label:SetText(addon.Text.merchantUsable)
            usable.label:ClearAllPoints(); usable.label:SetPoint("LEFT", usable, "LEFT", boxSize + 6 * s, 0)
            usable.label:SetJustifyH("LEFT"); usable.label:SetWordWrap(true)
            local labelWidth = inner - searchWidth - 18 * s - boxSize
            usable.label:SetSize(labelWidth, fieldHeight)
            local labelHeight = measure(usable.label, addon.Text.merchantUsable, "note", t.note, labelWidth)
            if labelHeight > fieldHeight then fieldHeight = math.ceil(labelHeight); usable:SetHeight(fieldHeight); usable.label:SetHeight(fieldHeight) end
            usable.fill:SetAlpha(0); usable.line:SetAlpha(0)
        else usable:Hide() end
        y = y + fieldHeight + 8 * s
        if buying then
            local x, chipHeight = 0, math.ceil(t.note * 1.7 + 4 * s)
            for _, key in ipairs(Presentation.CATEGORIES) do
                local chip = chips[key]
                local caption = addon.Text.merchantCategories[key] .. " " .. counts[key]
                local used = chipButton(chip, caption, state.category == key, chipHeight)
                if x > 0 and x + used > inner then x = 0; y = y + chipHeight + 6 * s end
                chip:ClearAllPoints(); chip:SetPoint("TOPLEFT", root, "TOPLEFT", left + x, -y)
                x = x + used + 6 * s
            end
            y = y + chipHeight + 10 * s
        else for _, chip in pairs(chips) do chip:Hide() end end
        c.listTop, c.buying = y, buying
    end
    local function layoutFooter(c)
        local s, u, width, inner, left, seal = c.s, c.u, c.width, c.inner, c.left, c.seal
        local buying, listTop = c.buying, c.listTop
        -- Rodapé, medido antes da lista para reservar a altura real.
        local footerY = 10 * s
        local function foot(object, value, role, size, hex, x, w)
            font(object, role, size, hex)
            object:ClearAllPoints(); object:SetPoint("TOPLEFT", footer, "TOPLEFT", x or left, -footerY)
            return measure(object, value, role, size, w or inner)
        end
        local purseText = price({ money = merchant.money or 0 })
        local purseHeight = foot(purse, purseText, "body", t.body, INK, left, inner * .45)
        local repairHeight = 0
        local info = merchant.repair
        if info.available then
            local percent = Presentation.Durability(info.durability)
            local duraText = percent and string.format(addon.Text.merchantDurability, percent) or ""
            durability:Show()
            local duraHeight = foot(durability, duraText, "caption", t.caption, MUTED, left + inner * .5, inner * .5)
            local buttonHeight = math.ceil(t.note * 1.8 + 6 * s)
            local caption = info.cost > 0 and addon.Text.merchantRepairAll .. " · " .. price({ money = info.cost }) or addon.Text.merchantRepairNone
            -- Cabe na metade direita, sob a durabilidade; senão, ganha linha própria abaixo da bolsa de
            -- moedas, com a largura do rótulo (até a largura interna), sem cortar o texto.
            local repairNeeded = math.ceil(options.Width(caption, "note", t.note) + 18 * s)
            local repairWide = repairNeeded > inner * .5
            local repairWidth = math.min(repairWide and inner or inner * .5, repairNeeded)
            local repairTop = duraHeight + 4 * s
            if repairWide then repairTop = math.max(purseHeight, duraHeight) + 4 * s end
            chipButton(repair, caption, false, buttonHeight); repair:SetWidth(repairWidth)
            repair:SetEnabled(info.cost > 0); repair:SetAlpha(info.cost > 0 and 1 or .55)
            repair:ClearAllPoints(); repair:SetPoint("TOPRIGHT", footer, "TOPRIGHT", -left, -(footerY + repairTop))
            repairHeight = repairTop + buttonHeight
            if info.guild and info.cost > 0 then
                local guildWidth = math.min(inner * .5, math.ceil(options.Width(addon.Text.merchantRepairGuild, "note", t.note) + 18 * s))
                chipButton(guild, addon.Text.merchantRepairGuild, false, buttonHeight); guild:SetWidth(guildWidth)
                guild:ClearAllPoints()
                -- Lado a lado quando os dois cabem à direita da bolsa de moedas; senão, um abaixo do outro.
                if not repairWide and repairWidth + guildWidth + 6 * s <= inner * .55 then
                    guild:SetPoint("TOPRIGHT", repair, "TOPLEFT", -6 * s, 0)
                else
                    guild:SetPoint("TOPRIGHT", repair, "BOTTOMRIGHT", 0, -4 * s)
                    repairHeight = repairHeight + 4 * s + buttonHeight
                end
            else guild:Hide() end
        else durability:SetText(""); durability:Hide(); repair:Hide(); guild:Hide() end
        footerY = footerY + math.max(purseHeight, repairHeight) + 8 * s
        footerY = footerY + foot(note, buying and addon.Text.merchantNoteBuy or addon.Text.merchantNoteBuyback,
            "caption", t.caption, MUTED) + 4 * s
        if notice then recorded:Show(); footerY = footerY + foot(recorded, notice, "caption", t.caption, seal) + 4 * s
        else recorded:SetText(""); recorded:Hide() end
        local footerHeight = math.ceil(footerY + 8 * s)
        footer:ClearAllPoints(); footer:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 0, 0); footer:SetSize(width, footerHeight)
        footerRule:SetHeight(math.max(1, s))
        -- Faixa da dica de rolagem, entre a lista e o rodapé.
        font(more, "caption", t.caption, SHARED.paperInkFaint)
        more:SetWidth(inner); more:SetText(addon.Text.cinemaMore)
        local hintHeight = math.max(t.note * 1.6, more:GetStringHeight())
        more:SetText(""); more:SetHeight(hintHeight)
        local bandHeight = math.max(20 * s, hintHeight + 6 * s)
        band:ClearAllPoints(); band:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", left, footerHeight); band:SetSize(inner, bandHeight)
        more:ClearAllPoints(); more:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT", 0, (bandHeight - hintHeight) / 2)
        local listHeight = math.max(1, layout.paperHeight - listTop - bandHeight - footerHeight)
        scroll:ClearAllPoints(); scroll:SetPoint("TOPLEFT", root, "TOPLEFT", left, -listTop)
        scroll:SetSize(inner, listHeight); child:SetWidth(inner)
        c.footerHeight = footerHeight
    end
    local function layoutRows(c)
        local s, u, width, inner, left, seal = c.s, c.u, c.width, c.inner, c.left, c.seal
        -- Linhas
        local list = Presentation.Rows(merchant, state)
        local ry = 0
        local iconSize = math.ceil(30 * u)
        for index, entry in ipairs(list) do
            local b = row(index); b.row = entry; b:Show(); b:SetAlpha(entry.soldOut and .55 or 1)
            local priceText = price(withIcons(entry.item, entry.cost))
            local priceWidth = math.min(inner * .5, math.ceil(options.Width(priceText, "body", t.body) + 6 * s))
            local textLeft = iconSize + 10 * s
            local textWidth = math.max(40 * s, inner - textLeft - priceWidth - 10 * s)
            b.icon:ClearAllPoints(); b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -4 * s); b.icon:SetSize(iconSize, iconSize)
            b.icon:SetTexture(entry.icon or ART.unknownItem)
            if entry.unusable then b.icon:SetVertexColor(1, .3, .3, 1) else b.icon:SetVertexColor(1, 1, 1, 1) end
            local nameHex = entry.unusable and RED or addon.ItemQuality.Paper(entry.quality or 1, INK)
            font(b.name, "body", t.body, nameHex)
            b.name:ClearAllPoints(); b.name:SetPoint("TOPLEFT", b, "TOPLEFT", textLeft, -3 * s)
            local caption = entry.name .. (entry.count and entry.count > 1 and " " .. string.format(addon.Text.merchantSoldQuantity, entry.count) or "")
            local nameHeight = measure(b.name, caption, "body", t.body, textWidth)
            local subHeight = 0
            if #entry.notes > 0 then
                b.sub:Show(); font(b.sub, "caption", t.caption, entry.unusable and RED or MUTED)
                b.sub:ClearAllPoints(); b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, 0)
                subHeight = measure(b.sub, table.concat(entry.notes, " · "), "caption", t.caption, textWidth)
            else b.sub:SetText(""); b.sub:Hide() end
            font(b.price, "body", t.body, entry.affordable and INK or RED)
            b.price:ClearAllPoints(); b.price:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, -3 * s)
            b.price:SetWordWrap(true)
            local priceHeight = measure(b.price, priceText, "body", t.body, priceWidth)
            local height = math.ceil(math.max(iconSize + 8 * s, nameHeight + subHeight + 8 * s, priceHeight + 6 * s))
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -ry); b:SetSize(inner, height)
            b.light:SetAlpha(0)
            ry = ry + height + 2 * s
        end
        for index = #list + 1, #rows do rows[index].row = nil; rows[index]:Hide(); actions.HideTooltip(rows[index]) end
        if #list == 0 then
            empty:Show(); font(empty, "italic", t.italic, MUTED)
            empty:ClearAllPoints(); empty:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -6 * s)
            ry = 6 * s + measure(empty, state.tab == "buyback" and addon.Text.merchantBuybackEmpty or addon.Text.merchantEmpty,
                "italic", t.italic, inner)
        else empty:SetText(""); empty:Hide() end
        -- Meia linha de folga: rolado até o fim, a última linha fica inteira acima da dica.
        child:SetHeight(math.max(1, ry + t.line * .5)); scroll:UpdateScrollChildRect()
        scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), scroll:GetVerticalScrollRange()))
        scrollHint()
    end
    local function layoutPanel(c)
        local s, u, width, inner, left, seal = c.s, c.u, c.width, c.inner, c.left, c.seal
        local footerHeight = c.footerHeight
        -- Painel de quantidade
        local item = panelItem()
        if panel and not item then panel = nil; model.quantityOpen = false end
        if panel then
            local projection = Presentation.Quantity(item, money(), panel.value)
            panel.value = projection.quantity
            box:Show(); box:ClearAllPoints(); box:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 16 * s, footerHeight + 8 * s)
            local boxInner = width - 64 * s
            local by = 12 * s
            local function boxText(object, value, role, size, hex, x, w)
                font(object, role, size, hex)
                object:ClearAllPoints(); object:SetPoint("TOPLEFT", box, "TOPLEFT", x or 16 * s, -by)
                return measure(object, value, role, size, w or boxInner)
            end
            by = by + boxText(boxKicker, panel.confirmOnly and addon.Text.merchantConfirmTitle or addon.Text.merchantQuantityTitle,
                "caption", t.caption, seal) + 2 * s
            by = by + boxText(boxName, item.name, "heading", t.heading, item.usable and addon.ItemQuality.Paper(item.quality or 1, INK) or RED) + 8 * s
            local control = math.ceil(t.heading * 1.6 + 4 * s)
            if panel.confirmOnly then
                minus:Hide(); plus:Hide()
                by = by + boxText(boxValue, string.format(addon.Text.merchantSoldQuantity, projection.quantity), "heading", t.heading, INK) + 4 * s
                boxLimit:SetText(""); boxLimit:Hide()
            else
                chipButton(minus, "−", false, control); minus:SetWidth(control)
                minus:ClearAllPoints(); minus:SetPoint("TOPLEFT", box, "TOPLEFT", 16 * s, -by)
                boxValue:Show(); font(boxValue, "heading", t.heading, INK)
                boxValue:ClearAllPoints(); boxValue:SetPoint("TOPLEFT", box, "TOPLEFT", 16 * s + control + 8 * s, -by)
                local valueWidth = math.ceil(options.Width(tostring(projection.limit), "heading", t.heading) + 12 * s)
                measure(boxValue, tostring(projection.quantity), "heading", t.heading, valueWidth); boxValue:SetJustifyH("CENTER")
                chipButton(plus, "+", false, control); plus:SetWidth(control)
                plus:ClearAllPoints(); plus:SetPoint("TOPLEFT", box, "TOPLEFT", 16 * s + control + valueWidth + 16 * s, -by)
                minus:SetEnabled(projection.quantity > item.stack); plus:SetEnabled(projection.quantity < projection.limit)
                boxLimit:Show(); font(boxLimit, "caption", t.caption, MUTED)
                local limitLeft = 16 * s + 2 * control + valueWidth + 28 * s
                boxLimit:ClearAllPoints(); boxLimit:SetPoint("TOPLEFT", box, "TOPLEFT", limitLeft, -(by + 4 * s))
                measure(boxLimit, string.format(addon.Text.merchantQuantityLimit, item.stack, projection.limit), "caption", t.caption,
                    math.max(40 * s, boxInner - limitLeft + 16 * s))
                by = by + control + 8 * s
            end
            by = by + boxText(boxTotal, addon.Text.merchantTotal .. ": " .. price(withIcons(item, projection.cost)), "body", t.body, INK) + 10 * s
            local actionHeight = math.ceil(t.note * 1.9 + 6 * s)
            local actionWidth = math.floor((boxInner - 8 * s) / 2)
            chipButton(cancel, addon.Text.merchantCancel, false, actionHeight); cancel:SetWidth(actionWidth)
            chipButton(confirm, addon.Text.merchantConfirm, true, actionHeight); confirm:SetWidth(actionWidth)
            confirm:SetEnabled(projection.valid)
            cancel:ClearAllPoints(); cancel:SetPoint("TOPLEFT", box, "TOPLEFT", 16 * s, -by)
            confirm:ClearAllPoints(); confirm:SetPoint("TOPLEFT", box, "TOPLEFT", 16 * s + actionWidth + 8 * s, -by)
            by = by + actionHeight + 12 * s
            box:SetSize(width - 32 * s, by); boxRule:SetHeight(math.max(1, 2 * s))
        else box:Hide() end
    end
    local function layoutDock(s, seal)
        local d = layout.dock
        -- Escala da peça: o deslocamento da âncora fica na medida do próprio pergaminho.
        local k = d.scale or 1
        dock:SetScale(k)
        dock:ClearAllPoints(); dock:SetPoint("TOPLEFT", parent, "TOPLEFT", d.left / k, -d.top / k); dock:SetSize(d.width, d.height)
        root:ClearAllPoints(); root:SetPoint("TOPLEFT", dock, "TOPLEFT", 0, 0); root:SetSize(d.column, d.height)
        -- Divisória: dois filetes na cor do selo e um losango no centro.
        local r, g, b = rgb(seal)
        for _, region in pairs(divider) do if d.divider > 0 then region:Show() else region:Hide() end end
        local center = d.column + d.divider / 2
        local gapLine = math.max(2, math.floor(d.divider * .25))
        for index, line in ipairs({ divider.line1, divider.line2 }) do
            line:SetColorTexture(r, g, b, .55); line:ClearAllPoints()
            line:SetPoint("TOP", dock, "TOPLEFT", center + (index == 1 and -gapLine or gapLine), -2.4 * d.em)
            line:SetSize(math.max(1, s), d.height - 4.4 * d.em)
        end
        local diamond = math.ceil(d.divider * .6)
        divider.diamond:SetColorTexture(r, g, b, .75); divider.diamond:ClearAllPoints()
        divider.diamond:SetPoint("CENTER", dock, "TOPLEFT", center, -d.height / 2); divider.diamond:SetSize(diamond, diamond)
        divider.center:ClearAllPoints(); divider.center:SetPoint("CENTER", divider.diamond, "CENTER", 0, 0)
        divider.center:SetSize(math.max(1, diamond - 3 * s), math.max(1, diamond - 3 * s))
        placePaper(d.width, d.height, s, model.theme, d.alpha)
        tint(divider.center, model.theme.paper, 1)
        tint(footerTint, model.theme.paperFooter, .93); tint(boxTint, model.theme.paperBox, 1)
    end
    function layoutAll()
        if not active or not merchant then return end
        local s, u = layout.scale, t.unit
        local d = layout.dock
        local em = d.em
        local width = d.column
        local left = math.floor(2 * em)
        local inner = width - left - math.floor(1.6 * em)
        local seal = View.Seal(model.theme)
        layoutDock(s, seal)
        local c = { s = s, u = u, em = em, width = width, inner = inner, left = left, seal = seal }
        layoutHead(c); layoutFooter(c); layoutRows(c); layoutPanel(c)
        bag.Place({ bag = model.bag, typography = t, scale = s, width = d.column, height = d.height, x = d.column + d.divider,
            theme = model.theme, seal = seal, accent = model.theme.accent, mode = "merchant", preferences = model.bagPreferences })
        model.junkOpen = bag.IsPanelOpen()
    end

    function m.Place(input, newLayout)
        model, layout, t = input, newLayout, newLayout.typography
        merchant = input.merchant
        local key = merchant and merchant.npc and (merchant.npc.guid or merchant.npc.name) or "merchant"
        if key ~= merchantKey or not state then
            merchantKey = key; state = Presentation.NewState(); panel = nil; notice = nil
            search:SetText(""); scroll:SetVerticalScroll(0); bag.Reset()
        end
        model.quantityOpen = panel ~= nil
        active = true; dock:Show(); dock:SetAlpha(1)
        layoutAll()
    end
    function m.Escape()
        if search:HasFocus() then search:ClearFocus(); return true end
        if bag.Escape() then return true end
        return closePanel()
    end
    function m.Confirm()
        if bag.IsPanelOpen() then return bag.Confirm() end
        return confirmPanel()
    end
    function m.IsPanelOpen() return panel ~= nil or bag.IsPanelOpen() end
    function m.Recorded(kind, payload)
        notice = Presentation.Recorded(kind, payload)
        -- Venda confirmada: o item aparece na aba Recompra, como no mockup aprovado.
        if kind == addon.Merchant.SALE and state and not panel then state.tab = "buyback"; scroll:SetVerticalScroll(0) end
        if active and notice then layoutAll() end
    end
    function m.Hide()
        active = false; panel = nil; box:Hide(); bag.Hide()
        if search:HasFocus() then search:ClearFocus() end
        for _, b in ipairs(rows) do actions.HideTooltip(b) end
        dock:Hide()
    end
    function m.Reset() merchantKey = nil; state = nil end
    -- Inspeção do autoteste: o pergaminho que contém a loja e a bolsa.
    function m.Surface() return dock end
    return m
end
