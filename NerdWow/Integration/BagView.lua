local _, addon = ...
-- Coluna da bolsa no pergaminho: cabeçalho, busca, Organizar, barra das bolsas, grade, sacola de suprimentos,
-- rodapé e confirmação do "Vender lixo". Reaproveitável: recebe posição, largura e modo ("merchant" ou "solo").
-- Botões de item: template nativo ContainerFrameItemButtonTemplate, suporte com SetID(bag) e botão com SetID(slot);
-- a aparência só usa métodos das regiões do template e regiões próprias guardadas fora do botão (Bolsa.md).
local View = {}
addon.BagView = View
local ART = { unknownItem = "Interface\\Icons\\INV_Misc_QuestionMark", border = "Interface\\Common\\WhiteIconFrame" }
-- Tokens comuns aos seis temas (Temas.md); papel, selo e destaque chegam pelo tema em Place.
local SHARED = addon.DialogueThemes.Resolve()
local INK, MUTED, REAGENT, LINE = SHARED.paperInk, SHARED.paperInkMuted, SHARED.reagent, SHARED.paperLine
local NATIVE = 37
local function rgb(hex)
    return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end
local function solid(parent, hex, alpha, layer, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub); local r, g, b = rgb(hex)
    t:SetColorTexture(r, g, b, alpha or 1); return t
end
local function shown(region, value) if region then if value then region:Show() else region:Hide() end end end

function View.New(parent, options)
    local b = {}
    local actions = options.Actions or addon.BagAPI
    local Bag = addon.Bag
    -- Estado e widgets ficam em tabelas para manter as funções dentro do limite de upvalues do Lua 5.1.
    local st = { offset = 0, query = "", hl = nil, active = false, panel = false, lines = {}, visible = {} }
    local w = { holders = {}, pool = {}, skins = {}, bars = {}, groups = {} }
    local function safe(fn, stage) return options.Safe(fn, stage) end
    local function changed() if options.Changed then options.Changed() end end
    local function label(owner, layer)
        local object = owner:CreateFontString(nil, layer or "OVERLAY", "GameFontNormal")
        object:SetJustifyH("LEFT"); object:SetJustifyV("TOP"); object:SetWordWrap(true); object:SetNonSpaceWrap(true)
        return object
    end
    local function font(object, role, size, hex, alpha)
        options.Font(object, role, size)
        object:SetShadowOffset(0, 0)
        local r, g, bl = rgb(hex or INK); object:SetTextColor(r, g, bl, alpha or 1)
    end
    local function textButton(owner)
        local btn = CreateFrame("Button", nil, owner); btn:RegisterForClicks("LeftButtonUp")
        btn.fill = solid(btn, LINE, 0); btn.fill:SetAllPoints()
        btn.label = label(btn); btn.label:SetJustifyH("CENTER"); btn.label:SetWordWrap(false)
        return btn
    end
    local col = CreateFrame("Frame", nil, parent); col:Hide(); col:EnableMouse(true)
    w.col = col
    w.kicker, w.title, w.free = label(col), label(col), label(col)
    w.free:SetJustifyH("RIGHT"); w.free:SetWordWrap(false)
    w.search = CreateFrame("EditBox", nil, col)
    w.search:SetAutoFocus(false); w.search:SetMultiLine(false); w.search:EnableMouse(true); w.search:SetMaxLetters(64)
    w.search.line = solid(w.search, LINE, .5); w.search.line:SetPoint("BOTTOMLEFT"); w.search.line:SetPoint("BOTTOMRIGHT")
    w.search.placeholder = label(w.search); w.search.placeholder:SetWordWrap(false)
    w.sort = textButton(col)
    w.barHint = label(col); w.barHint:SetWordWrap(false)
    w.rule = solid(col, LINE, .5, "ARTWORK")
    w.grid = CreateFrame("Frame", nil, col); w.grid:EnableMouseWheel(true)
    w.band = CreateFrame("Frame", nil, col); w.more = label(w.band); w.more:SetWordWrap(false); w.more:SetJustifyH("RIGHT")
    w.footer = CreateFrame("Frame", nil, col); w.footer:SetFrameLevel(w.grid:GetFrameLevel() + 12); w.footer:EnableMouse(true)
    w.footerTint = solid(w.footer, SHARED.paperFooter, .93); w.footerTint:SetAllPoints()
    w.footerRule = solid(w.footer, SHARED.paperRule, .25, "ARTWORK"); w.footerRule:SetPoint("TOPLEFT"); w.footerRule:SetPoint("TOPRIGHT")
    w.purse, w.currencies, w.hint = label(w.footer), label(w.footer), label(w.footer)
    w.junk = textButton(w.footer)
    -- Confirmação do "Vender lixo", dentro da coluna e acima da grade.
    w.box = CreateFrame("Frame", nil, col); w.box:Hide(); w.box:EnableMouse(true); w.box:SetFrameLevel(w.footer:GetFrameLevel() + 4)
    w.boxTint = solid(w.box, SHARED.paperBox, 1); w.boxTint:SetAllPoints()
    w.boxRule = solid(w.box, LINE, .55, "ARTWORK"); w.boxRule:SetPoint("TOPLEFT"); w.boxRule:SetPoint("TOPRIGHT")
    w.boxKicker, w.boxCount, w.boxTotal, w.boxWarn, w.boxNote = label(w.box), label(w.box), label(w.box), label(w.box), label(w.box)
    w.cancel, w.confirm = textButton(w.box), textButton(w.box)

    local function bagName(bag)
        return bag.name or (bag.id == Bag.BACKPACK and addon.Text.bagBackpack
            or bag.reagent and addon.Text.bagReagent or ("Bolsa " .. bag.id))
    end
    local layoutAll
    for index = 1, Bag.MAX_BAGS do
        local bar = CreateFrame("Button", nil, col)
        bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        bar:SetScript("OnClick", safe(function(_, button)
            if actions.InCombat() then return end
            if button == "RightButton" then
                if actions.ShowAssignments then actions.ShowAssignments(bar, bar.bagID) end
            elseif st.preferences.bagMode == "tabs" then
                st.selected, st.offset = bar.bagID, 0
                layoutAll()
            end
        end, "bag_bar"))
        bar.frame = solid(bar, SHARED.meterFrame, 1); bar.frame:SetAllPoints()
        bar.fill = solid(bar, SHARED.meterWell, 1, "BORDER"); bar.icon = bar:CreateTexture(nil, "ARTWORK")
        bar.mark = solid(bar, REAGENT, 1, "OVERLAY")
        bar:SetScript("OnEnter", safe(function()
            st.hl = bar.bagID; layoutAll()
            actions.ShowBagTooltip(bar, string.format(addon.Text.bagSlots, bar.caption or "", bar.size or 0))
        end, "bag_bar"))
        bar:SetScript("OnLeave", safe(function() st.hl = nil; actions.HideTooltip(bar); layoutAll() end, "bag_bar"))
        w.bars[index] = bar
    end
    for index = 1, Bag.MAX_BAGS * 8 do
        local group = { name = label(w.grid), free = label(w.grid) }
        group.name:SetWordWrap(false); group.free:SetJustifyH("RIGHT")
        w.groups[index] = group
    end
    local function closePanel()
        if not st.panel then return false end
        st.panel = false; w.box:Hide(); changed()
        return true
    end
    function b.Confirm()
        if not st.panel then return false end
        local plan = st.model and Bag.JunkPlan(st.model)
        closePanel()
        if plan and plan.enabled then actions.SellJunk() end
        return true
    end
    w.cancel:SetScript("OnClick", safe(function() closePanel() end, "bag_junk"))
    w.confirm:SetScript("OnClick", safe(function() b.Confirm() end, "bag_junk"))
    w.junk:SetScript("OnClick", safe(function()
        local plan = st.model and Bag.JunkPlan(st.model)
        if not plan or not plan.enabled or st.mode ~= "merchant" then return end
        st.panel = true; layoutAll(); changed()
    end, "bag_junk"))
    w.sort:SetScript("OnClick", safe(function() closePanel(); actions.Sort() end, "bag_sort"))
    w.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    w.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    w.search:SetScript("OnTextChanged", safe(function(self, userInput)
        if not userInput then return end
        st.text = self:GetText() or ""; st.query = Bag.Query(st.text); layoutAll()
    end, "bag_search"))
    w.grid:SetScript("OnMouseWheel", safe(function(_, delta)
        if not st.active then return end
        st.offset = math.max(0, math.min(st.maxOffset or 0, st.offset - (delta > 0 and 1 or -1) * math.max(1, math.floor(st.page or 1))))
        layoutAll()
    end, "bag_scroll"))

    -- Botões de item ----------------------------------------------------------------------------
    local function holder(bagID)
        local frame = w.holders[bagID]
        if frame then return frame end
        frame = CreateFrame("Frame", nil, w.grid); frame:SetID(bagID); frame:SetAllPoints(w.grid)
        w.holders[bagID] = frame; w.pool[bagID] = {}
        return frame
    end
    -- Nada é criado em combate (regra 2.8): o espaço sem botão espera o fim do combate.
    local function itemButton(bagID, slot)
        local pool = w.pool[bagID]
        local button = pool and pool[slot]
        if button or actions.InCombat() then return button end
        holder(bagID)
        pool = w.pool[bagID]
        button = actions.CreateItemButton(w.holders[bagID])
        if not button then return nil end
        -- O template fixa frameLevel="10"; o botão sobe acima do papel e fica abaixo do rodapé e da confirmação.
        button:SetID(slot); button:SetFrameLevel(w.grid:GetFrameLevel() + 4)
        local skin = { bg = solid(button, SHARED.slot, .9, "BACKGROUND", -7), reagent = solid(button, REAGENT, 1, "ARTWORK") }
        skin.reagent:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 2, 2); skin.reagent:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
        skin.reagent:SetHeight(3); skin.bg:SetAllPoints(button)
        skin.level = label(button, "OVERLAY"); skin.level:SetWordWrap(false)
        button:Hide()
        w.skins[button] = skin; pool[slot] = button
        return button
    end
    function b.Prime(model)
        if not model or actions.InCombat() then return end
        for _, bag in ipairs(model.bags) do
            for slot = 1, bag.size do itemButton(bag.id, slot) end
        end
    end
    local function paint(button, cell)
        local preferences = st.preferences
        local skin, item = w.skins[button], cell.item
        local matches = Bag.Matches(item, st.query)
        local dim = st.hl ~= nil and cell.bag ~= st.hl
        button:SetAlpha(dim and .3 or 1)
        local reagent = st.reagentIDs[cell.bag] == true
        shown(skin.reagent, reagent)
        if item then
            skin.bg:SetColorTexture(.16, .12, .09, .92)
            if button.icon then
                button.icon:SetTexture(item.icon or ART.unknownItem); button.icon:Show()
                local tone = item.locked and .45 or 1; button.icon:SetVertexColor(tone, tone, tone, 1)
            end
            if button.Count then
                if item.count > 1 then
                    local digits = tostring(item.count)
                    button.Count:ClearAllPoints()
                    button.Count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
                    button.Count:SetWordWrap(false)
                    button.Count:SetFont("Fonts\\ARIALN.TTF", math.min(11, 43 / #digits), "OUTLINE")
                    button.Count:SetText(digits)
                end
                shown(button.Count, item.count > 1)
            end
            if button.IconBorder then
                local quality = item.quality or 1
                if quality >= 2 then button.IconBorder:SetTexture(ART.border); button.IconBorder:SetVertexColor(rgb(addon.ItemQuality.Color(quality))) end
                shown(button.IconBorder, quality >= 2)
            end
            shown(button.JunkIcon, item.junk and preferences.bagJunkMark ~= false)
            local isNew = item.isNew and preferences.bagNewItems ~= false
            shown(button.NewItemTexture, isNew)
            if button.newitemglowAnim then
                if isNew and not button.newitemglowAnim:IsPlaying() then button.newitemglowAnim:Play()
                elseif not isNew and button.newitemglowAnim:IsPlaying() then button.newitemglowAnim:Stop() end
            end
            local level = preferences.bagItemLevel ~= false and item.equipment and item.level and tostring(item.level) or ""
            if level ~= "" then font(skin.level, "number", st.context.t.number, SHARED.itemLevel) end
            skin.level:SetText(level); shown(skin.level, level ~= "")
        else
            do local r, g, bl = rgb(SHARED.slotEmpty); skin.bg:SetColorTexture(r, g, bl, .16) end
            if button.icon then button.icon:SetTexture(nil); button.icon:Hide() end
            shown(button.Count, false); shown(button.IconBorder, false); shown(button.JunkIcon, false); shown(button.NewItemTexture, false)
            if button.newitemglowAnim and button.newitemglowAnim:IsPlaying() then button.newitemglowAnim:Stop() end
            skin.level:SetText(""); skin.level:Hide()
        end
        shown(button.searchOverlay, not matches)
        skin.level:ClearAllPoints(); skin.level:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -1)
    end

    -- Layout ------------------------------------------------------------------------------------
    local function head(c)
        local t, em, left, inner, model = c.t, c.em, c.left, c.inner, st.model
        local y = 1.6 * em
        local function place(object, value, role, size, hex, x, width)
            font(object, role, size, hex)
            object:ClearAllPoints(); object:SetPoint("TOPLEFT", col, "TOPLEFT", x or left, -y)
            return options.Height(object, value, role, size, width or inner)
        end
        local kicker = model.owner and string.format(addon.Text.bagKicker, model.owner) or addon.Text.bagKickerUnknown
        y = y + place(w.kicker, kicker, "caption", t.caption, c.seal) + 2 * c.s
        local freeText = string.format(addon.Text.bagFree, model.main.free, model.main.total)
        local freeWidth = math.ceil(options.Width(freeText, "note", t.note) + 4)
        local titleHeight = place(w.title, addon.Text.bagTitle, "title", t.title, SHARED.paperInkStrong, left, inner - freeWidth - 8 * c.s)
        font(w.free, "note", t.note, MUTED); w.free:SetText(freeText)
        w.free:ClearAllPoints(); w.free:SetPoint("BOTTOMRIGHT", col, "TOPLEFT", left + inner, -(y + titleHeight))
        w.free:SetSize(freeWidth, t.note * 1.5)
        y = y + titleHeight + .6 * em
        -- Busca e Organizar
        local fieldHeight = math.ceil(t.body * 1.7 + 4 * c.s)
        local sortCaption = addon.Text.bagSort
        local sortWidth = math.ceil(options.Width(sortCaption, "note", t.note) + 1.2 * em)
        font(w.sort.label, "note", t.note, INK); w.sort.label:SetText(sortCaption)
        w.sort:SetSize(sortWidth, fieldHeight); w.sort.label:ClearAllPoints(); w.sort.label:SetAllPoints(w.sort)
        local combat = actions.InCombat()
        w.sort:SetEnabled(not combat); w.sort:SetAlpha(combat and .5 or 1); w.sort.fill:SetAlpha(.12)
        w.sort:ClearAllPoints(); w.sort:SetPoint("TOPRIGHT", col, "TOPLEFT", left + inner, -y); w.sort:Show()
        local searchWidth = inner - sortWidth - .6 * em
        font(w.search, "body", t.body, INK)
        w.search:ClearAllPoints(); w.search:SetPoint("TOPLEFT", col, "TOPLEFT", left, -y); w.search:SetSize(searchWidth, fieldHeight)
        w.search.line:SetHeight(math.max(1, c.s))
        if not w.search:HasFocus() and (w.search:GetText() or "") ~= (st.text or "") then w.search:SetText(st.text or "") end
        font(w.search.placeholder, "italic", t.italic, MUTED, .7)
        w.search.placeholder:SetText((st.text or "") == "" and addon.Text.bagSearch or "")
        w.search.placeholder:ClearAllPoints(); w.search.placeholder:SetPoint("LEFT", w.search, "LEFT", 0, 0)
        w.search.placeholder:SetSize(searchWidth, fieldHeight)
        y = y + fieldHeight + .5 * em
        -- Barra das bolsas equipadas
        local barSize = math.ceil(2.3 * em)
        local x = 0
        for index, bag in ipairs(model.bags) do
            local bar = w.bars[index]
            bar.bagID, bar.size = bag.id, bag.size
            bar.caption = bagName(bag)
            bar:SetSize(barSize, barSize); bar:ClearAllPoints(); bar:SetPoint("TOPLEFT", col, "TOPLEFT", left + x, -y)
            local edge = math.max(1, math.floor(barSize * .07))
            bar.fill:ClearAllPoints(); bar.fill:SetPoint("TOPLEFT", bar, "TOPLEFT", edge, -edge); bar.fill:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -edge, edge)
            bar.icon:ClearAllPoints(); bar.icon:SetPoint("TOPLEFT", bar, "TOPLEFT", edge * 2, -edge * 2)
            bar.icon:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -edge * 2, edge * 2); bar.icon:SetTexture(bag.icon or ART.unknownItem)
            bar.frame:SetColorTexture(rgb((st.hl == bag.id or st.preferences.bagMode == "tabs" and st.selected == bag.id) and c.accent or (bag.reagent and REAGENT or SHARED.meterFrame)))
            bar.mark:ClearAllPoints(); bar.mark:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", edge, edge)
            bar.mark:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -edge, edge); bar.mark:SetHeight(edge * 2); shown(bar.mark, bag.reagent)
            bar:Show()
            x = x + barSize + .35 * em
        end
        for index = #model.bags + 1, #w.bars do w.bars[index]:Hide() end
        font(w.barHint, "caption", t.caption, MUTED)
        w.barHint:ClearAllPoints(); w.barHint:SetPoint("LEFT", col, "TOPLEFT", left + x + .2 * em, -(y + barSize / 2))
        local hintRoom = math.max(1, inner - x - .2 * em)
        w.barHint:SetSize(hintRoom, t.caption * 1.5)
        -- A dica só aparece inteira: medida na fonte real, some quando não cabe ao lado das barras.
        w.barHint:SetText(options.Width(addon.Text.bagBarHint, "caption", t.caption) <= hintRoom and addon.Text.bagBarHint or "")
        y = y + barSize + .5 * em
        w.rule:ClearAllPoints(); w.rule:SetPoint("TOPLEFT", col, "TOPLEFT", left, -y); w.rule:SetSize(inner, math.max(1, c.s))
        c.listTop = y + .5 * em
    end
    local function foot(c)
        local t, em, left, inner, model = c.t, c.em, c.left, c.inner, st.model
        local y = .6 * em
        local function place(object, value, role, size, hex, x, width)
            font(object, role, size, hex)
            object:ClearAllPoints(); object:SetPoint("TOPLEFT", w.footer, "TOPLEFT", x or left, -y)
            return options.Height(object, value, role, size, width or inner)
        end
        local purseWidth = inner * .5
        local purseHeight = place(w.purse, options.Price({ money = model.money or 0 }), "body", t.body, INK, left, purseWidth)
        local parts = {}
        for _, currency in ipairs(model.currencies) do
            parts[#parts + 1] = (currency.icon and "|T" .. tostring(currency.icon) .. ":0:0:0:0|t " or "") .. tostring(currency.quantity)
        end
        local currencyHeight = place(w.currencies, table.concat(parts, "   "), "note", t.note, MUTED, left + purseWidth, inner - purseWidth)
        w.currencies:SetJustifyH("RIGHT")
        y = y + math.max(purseHeight, currencyHeight) + .4 * em
        local plan = Bag.JunkPlan(model)
        c.plan = plan
        if st.mode == "merchant" and model.junkEnabled then
            local count = plan.count == 1 and addon.Text.bagJunkItem or string.format(addon.Text.bagJunkItems, plan.count)
            local caption = addon.Text.bagJunk .. " · " .. count .. (plan.value > 0 and " · " .. options.Price({ money = plan.value }) or "")
            local height = math.ceil(t.note * 1.8 + 6 * c.s)
            font(w.junk.label, "note", t.note, plan.enabled and SHARED.onSeal or INK)
            w.junk.label:SetText(caption)
            local width = math.min(inner, math.ceil(options.Width(caption, "note", t.note) + 1.2 * em))
            w.junk:SetSize(width, height); w.junk.label:ClearAllPoints(); w.junk.label:SetAllPoints(w.junk)
            w.junk.fill:SetColorTexture(rgb(plan.enabled and c.seal or c.theme.paperDisabled))
            w.junk.fill:SetAlpha(plan.enabled and 1 or .32); w.junk:SetEnabled(plan.enabled); w.junk:SetAlpha(1)
            w.junk:ClearAllPoints(); w.junk:SetPoint("TOPLEFT", w.footer, "TOPLEFT", left, -y); w.junk:Show()
            y = y + height + .4 * em
        else w.junk:Hide() end
        local hint = actions.InCombat() and addon.Text.bagCombat
            or (st.mode == "merchant" and addon.Text.bagHintMerchant or addon.Text.bagHintSolo)
        y = y + place(w.hint, hint, "caption", t.caption, MUTED) + .6 * em
        local height = math.ceil(y + .4 * em)
        w.footer:ClearAllPoints(); w.footer:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, 0); w.footer:SetSize(c.width, height)
        w.footerRule:SetHeight(math.max(1, c.s))
        font(w.more, "caption", t.caption, SHARED.paperInkFaint); w.more:SetText(addon.Text.cinemaMore)
        w.more:SetWidth(inner)
        local hintHeight = math.max(t.note * 1.6, w.more:GetStringHeight())
        local bandHeight = math.ceil(hintHeight + .3 * em)
        w.band:ClearAllPoints(); w.band:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", left, height); w.band:SetSize(inner, bandHeight)
        w.more:ClearAllPoints(); w.more:SetPoint("BOTTOMRIGHT", w.band, "BOTTOMRIGHT", 0, (bandHeight - hintHeight) / 2); w.more:SetHeight(hintHeight)
        c.footerHeight, c.bandHeight = height, bandHeight
    end
    local function grid(c)
        local t, em, left, inner = c.t, c.em, c.left, c.inner
        local area = math.max(1, c.height - c.listTop - c.footerHeight - c.bandHeight)
        local pref = st.preferences
        local columns, size, gap = Bag.GridSize(inner, area, em, pref.bagColumns, pref.bagSlotSize)
        w.grid:ClearAllPoints(); w.grid:SetPoint("TOPLEFT", col, "TOPLEFT", left, -c.listTop); w.grid:SetSize(inner, area)
        local lines = Bag.Lines(st.model, columns, pref.bagGrid, pref.bagMode, st.selected)
        local groupHeight = math.ceil(t.note * 1.9)
        local function heightOf(line) return line.kind == "group" and groupHeight or size + gap end
        -- Rolagem por linhas inteiras: o maior deslocamento ainda mostra a última linha.
        local tail, maxOffset = 0, #lines
        for index = #lines, 1, -1 do
            tail = tail + heightOf(lines[index])
            if tail > area + gap then break end
            maxOffset = index - 1
        end
        st.maxOffset = math.max(0, maxOffset)
        st.offset = math.max(0, math.min(st.offset, st.maxOffset))
        local used, y, shownLines = {}, 0, 0
        local groupIndex = 0
        for index = st.offset + 1, #lines do
            local line = lines[index]
            local h = heightOf(line)
            if y + h > area + gap then break end
            shownLines = shownLines + 1
            if line.kind == "group" then
                groupIndex = groupIndex + 1
                local g = w.groups[groupIndex]
                font(g.name, "number", t.number, MUTED); font(g.free, "note", t.note, MUTED)
                local caption = line.bag and bagName(line.bag) or addon.Text.bagCategories[line.group] or addon.Text.bagReagent
                g.name:SetText(caption:upper())
                g.free:SetText(line.free and string.format(addon.Text.bagReagentFree, line.free) or "")
                g.name:ClearAllPoints(); g.name:SetPoint("BOTTOMLEFT", w.grid, "TOPLEFT", 0, -(y + h - .2 * em)); g.name:SetSize(inner * .7, t.note * 1.5)
                g.free:ClearAllPoints(); g.free:SetPoint("BOTTOMRIGHT", w.grid, "TOPLEFT", inner, -(y + h - .2 * em)); g.free:SetSize(inner * .3, t.note * 1.5)
                g.name:Show(); g.free:Show()
            else
                for column, cell in ipairs(line.cells) do
                    local button = itemButton(cell.bag, cell.slot)
                    if button then
                        local scale = size / NATIVE
                        button:SetScale(scale); button:ClearAllPoints()
                        button:SetPoint("TOPLEFT", w.grid, "TOPLEFT", ((column - 1) * (size + gap)) / scale, -y / scale)
                        paint(button, cell); button:Show()
                        used[button] = true
                    end
                end
            end
            y = y + h
        end
        for index = groupIndex + 1, #w.groups do w.groups[index].name:Hide(); w.groups[index].free:Hide() end
        for _, pool in pairs(w.pool) do for _, button in pairs(pool) do if not used[button] then button:Hide() end end end
        st.page = math.max(1, shownLines - 1)
        w.more:SetText(st.maxOffset > 0 and (st.offset < st.maxOffset and addon.Text.cinemaMore or addon.Text.cinemaPrevious) or "")
    end
    local function panel(c)
        if not st.panel or not c.plan or not c.plan.enabled then if st.panel then st.panel = false; changed() end; w.box:Hide(); return end
        local t, em, inner, plan = c.t, c.em, c.inner, c.plan
        local by, left = .8 * em, .9 * em
        local boxInner = inner - 2 * left
        local function text(object, value, role, size, hex)
            font(object, role, size, hex)
            object:ClearAllPoints(); object:SetPoint("TOPLEFT", w.box, "TOPLEFT", left, -by)
            return options.Height(object, value, role, size, boxInner)
        end
        w.box:Show()
        by = by + text(w.boxKicker, addon.Text.bagJunkTitle, "caption", t.caption, c.seal) + 2 * c.s
        local count = plan.count == 1 and addon.Text.bagJunkItem or string.format(addon.Text.bagJunkItems, plan.count)
        by = by + text(w.boxCount, count, "heading", t.heading, INK) + .4 * em
        by = by + text(w.boxTotal, addon.Text.merchantTotal .. ": " .. options.Price({ money = plan.value }), "body", t.body, INK) + .4 * em
        if plan.overflow then
            w.boxWarn:Show()
            by = by + text(w.boxWarn, string.format(addon.Text.bagJunkOverflow, addon.Merchant.MAX_BUYBACK), "caption", t.caption, SHARED.paperAlert) + .4 * em
        else w.boxWarn:SetText(""); w.boxWarn:Hide() end
        by = by + text(w.boxNote, addon.Text.bagJunkNote, "caption", t.caption, MUTED) + .6 * em
        local actionHeight = math.ceil(t.note * 1.9 + 6 * c.s)
        local actionWidth = math.floor((boxInner - .5 * em) / 2)
        for _, pair in ipairs({ { w.cancel, addon.Text.merchantCancel, false }, { w.confirm, addon.Text.bagJunkConfirm, true } }) do
            local btn = pair[1]
            font(btn.label, "note", t.note, pair[3] and SHARED.onSeal or INK); btn.label:SetText(pair[2])
            btn:SetSize(actionWidth, actionHeight); btn.label:ClearAllPoints(); btn.label:SetAllPoints(btn)
            btn.fill:SetAlpha(pair[3] and .78 or .1); btn:Show()
        end
        w.cancel:ClearAllPoints(); w.cancel:SetPoint("TOPLEFT", w.box, "TOPLEFT", left, -by)
        w.confirm:ClearAllPoints(); w.confirm:SetPoint("TOPLEFT", w.box, "TOPLEFT", left + actionWidth + .5 * em, -by)
        by = by + actionHeight + .8 * em
        w.box:ClearAllPoints(); w.box:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", c.left, c.footerHeight + .4 * em)
        w.box:SetSize(inner, by); w.boxRule:SetHeight(math.max(1, 2 * c.s))
    end
    function layoutAll()
        if not st.active or not st.model then return end
        local c = st.context
        col:ClearAllPoints(); col:SetPoint("TOPLEFT", parent, "TOPLEFT", c.x, 0); col:SetSize(c.width, c.height)
        head(c); foot(c); grid(c); panel(c)
    end

    -- input = { bag = modelo, typography, scale, width, height, x, theme, seal, accent, mode = "merchant"|"solo" }
    function b.Place(input)
        local model = input.bag
        if type(model) ~= "table" then b.Hide(); return end
        st.reagentIDs = {}
        for _, bag in ipairs(model.bags) do if bag.reagent then st.reagentIDs[bag.id] = true end end
        local preferences = input.preferences or {}
        if preferences.bagMode ~= st.bagMode or preferences.bagGrid ~= st.bagGrid then st.offset = 0 end
        st.bagMode, st.bagGrid, st.preferences = preferences.bagMode, preferences.bagGrid, preferences
        if input.selected ~= nil then st.selected = input.selected end
        local selectedExists
        for _, bag in ipairs(model.bags) do if bag.id == st.selected then selectedExists = true end end
        if not selectedExists then st.selected = model.bags[1] and model.bags[1].id end
        st.model, st.mode = model, input.mode or "merchant"
        b.Prime(model)
        local em = input.typography.body
        st.context = { t = input.typography, s = input.scale, em = em, width = input.width, height = input.height, x = input.x,
            left = math.floor(1.6 * em), inner = input.width - math.floor(1.6 * em) - math.floor(2 * em),
            theme = input.theme or SHARED }
        local theme = st.context.theme
        st.context.seal, st.context.accent = input.seal or theme.seal, input.accent or theme.accent
        local function tint(object, hex, alpha) local r, g, bl = rgb(hex); object:SetColorTexture(r, g, bl, alpha) end
        tint(w.footerTint, theme.paperFooter, .93); tint(w.boxTint, theme.paperBox, 1)
        st.active = true; col:Show()
        layoutAll()
    end
    function b.Escape()
        if w.search:HasFocus() then w.search:ClearFocus(); return true end
        return closePanel()
    end
    function b.IsPanelOpen() return st.panel == true end
    -- Inspeção (autoteste): rolagem da grade e o frame que recebe a roda do mouse.
    function b.Scroll() return { offset = st.offset, maxOffset = st.maxOffset or 0, page = st.page or 1, grid = w.grid } end
    function b.Hide()
        st.active = false; st.panel = false; st.hl = nil; w.box:Hide()
        if w.search:HasFocus() then w.search:ClearFocus() end
        col:Hide()
    end
    -- Novo vendedor ou nova abertura: busca e rolagem voltam ao início.
    function b.Reset()
        st.offset, st.text, st.query, st.hl, st.panel, st.selected = 0, "", "", nil, false, nil
        w.search:SetText("")
    end
    return b
end
