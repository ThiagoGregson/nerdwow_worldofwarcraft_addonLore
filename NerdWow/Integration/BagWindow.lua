local _, addon = ...
local Window = {}
addon.BagWindow = Window
local NAME = "NerdWowBagWindow"
-- Blizzard_FrameXML/Bindings_Standard.xml (Retail 12.1.7).
local BINDINGS = {
    { "OPENALLBAGS", -1 }, { "TOGGLEBACKPACK", 0 },
    { "TOGGLEBAG1", 4 }, { "TOGGLEBAG2", 3 }, { "TOGGLEBAG3", 2 }, { "TOGGLEBAG4", 1 },
    { "TOGGLEREAGENTBAG1", 5 },
}
local CLICK_BUTTON = "LeftButton"

function Window.CheckBindings(enabled)
    local getKey, getAction = rawget(_G, "GetBindingKey"), rawget(_G, "GetBindingAction")
    if type(getKey) ~= "function" or type(getAction) ~= "function" then return nil end
    local checks = {}
    for _, binding in ipairs(BINDINGS) do
        local command = binding[1]
        local expected = enabled and ("CLICK " .. NAME .. command .. ":" .. CLICK_BUTTON) or command
        for _, key in ipairs({ getKey(command) }) do
            checks[#checks + 1] = { command = command, key = key, passed = getAction(key, true) == expected }
        end
    end
    return checks
end

function Window.Initialize(settings)
    if not addon.BagAPI.Available() or not EventRegistry or not SetOverrideBindingClick then return end
    local api = addon.BagAPI
    local events = CreateFrame("Frame")
    local root, bag, placePaper, selected, meter
    local appliedTheme -- chave do tema da última abertura (inspeção do autoteste)
    local buttons = {}
    local ready, queued, bindingsDirty = false, false, true
    local function safe(fn, stage)
        return function(...)
            local ok, fault = addon.DiagnosticAPI.Try(fn, ...)
            if not ok then
                if root then root:Hide() end
                addon.DiagnosticAPI.Record("interface", "bag_window_failed", fault, { stage = stage })
            end
        end
    end
    local function read()
        local raw = api.Read()
        return raw and addon.Bag.Snapshot(raw)
    end
    local function nativeOpen()
        return IsAnyBagOpen() or MerchantFrame:IsShown()
    end
    local function width(value, file, size)
        addon.FontAPI.Apply(meter, file, size)
        meter:SetText(value)
        local measured = meter:GetUnboundedStringWidth()
        return measured and measured > 0 and measured or #value * size * .55
    end
    local function height(object, value, file, size, available)
        addon.FontAPI.Apply(object, file, size)
        object:SetSize(math.max(1, available), 10000)
        object:SetText(value)
        local measured = object:GetStringHeight()
        local fallback = math.max(1, math.ceil(width(value, file, size) / math.max(1, available))) * size * 1.45
        local result = math.ceil(measured and measured > 0 and math.max(size * 1.45, measured) or fallback)
        object:SetHeight(result)
        return result
    end
    local function layout(model, initialBag)
        if not model then root:Hide(); return end
        local viewport = addon.DiagnosticAPI.Dimensions(UIParent)
        local preferences = settings.Get()
        local typography = addon.FontAPI.Scale(preferences.textSize)
        local layout = addon.MerchantPresentation.Layout(viewport.viewportWidth, viewport.viewportHeight, nil, typography)
        if not layout then root:Hide(); return end
        local dock, scale = layout.dock, layout.scale
        local top = viewport.viewportWidth * (viewport.viewportWidth / viewport.viewportHeight > 2 and .10 or .11)
        if MinimapCluster and MinimapCluster:IsShown() then
            local bottom = addon.DialogueAPI.Reader().Plain(MinimapCluster:GetBottom())
            if type(bottom) == "number" then top = math.max(top, viewport.viewportHeight - bottom + 14 * scale) end
        end
        local available = viewport.viewportHeight - top - viewport.viewportHeight * .075
        if available < typography.body * 12 then root:Hide(); return end
        root:ClearAllPoints()
        root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", dock.left + dock.column + dock.divider, -top)
        root:SetSize(dock.column, available)
        local faction = addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))
        local theme = addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(), { faction = faction }, addon.DialogueThemes.Fixed(preferences))
        placePaper(dock.column, available, scale, theme); appliedTheme = theme.key
        bag.Place({ bag = model, typography = typography, scale = scale, width = dock.column, height = available, x = 0,
            theme = theme, seal = addon.MerchantView.Seal(theme), accent = theme.accent, mode = "solo", preferences = preferences,
            selected = initialBag })
    end
    local toggle = safe(function(id)
        if not settings.Read("bagEnabled") or nativeOpen() then return end
        if root:IsShown() and selected == id then root:Hide(); return end
        if not ContainerFrame_AllowedToOpenBags() then return end
        local model = read()
        if not model then return end
        if id > 0 then
            local found
            for _, entry in ipairs(model.bags) do if entry.id == id then found = true end end
            if not found then return end
        end
        if not root:IsShown() then bag.Reset() end
        selected = id
        root:Show()
        layout(model, id >= 0 and id or nil)
    end, "bag_toggle")
    local function create()
        root = CreateFrame("Frame", NAME, UIParent)
        root:Hide()
        root:SetFrameStrata("MEDIUM")
        table.insert(UISpecialFrames, NAME)
        meter = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        meter:SetPoint("TOPLEFT"); meter:SetAlpha(0); meter:SetWordWrap(false)
        placePaper = addon.MerchantView.Paper(root)
        bag = addon.BagView.New(root, { Font = addon.FontAPI.Apply, Width = width, Height = height,
            Safe = safe, Price = addon.MerchantView.Price })
        root:SetScript("OnHide", function()
            bag.Hide(); selected = nil
            if addon.SelfTestAPI then addon.SelfTestAPI.InterfaceClosed() end
        end)
        for _, binding in ipairs(BINDINGS) do
            local command, id = binding[1], binding[2]
            local input = CreateFrame("Button", NAME .. command, UIParent)
            input:RegisterForClicks("LeftButtonUp")
            input:SetScript("OnClick", function() toggle(id) end)
            buttons[command] = input
        end
        addon.FontAPI.Watch(function()
            if root:IsShown() then safe(function() layout(read()) end, "bag_fonts")() end
        end, "bag")
    end
    local function refreshBindings()
        if api.InCombat() or not bindingsDirty then return end
        bindingsDirty = false
        ClearOverrideBindings(events)
        if not settings.Read("bagEnabled") or nativeOpen() then return end
        for _, binding in ipairs(BINDINGS) do
            local command = binding[1]
            for _, key in ipairs({ GetBindingKey(command) }) do
                SetOverrideBindingClick(events, false, key, NAME .. command, CLICK_BUTTON)
            end
        end
    end
    local function update()
        if not ready then return end
        if not root then
            if api.InCombat() then return end
            create()
        end
        refreshBindings()
        if nativeOpen() or not settings.Read("bagEnabled") then root:Hide() end
        if not settings.Read("bagEnabled") then return end
        if root:IsShown() then layout(read())
        elseif not api.InCombat() then bag.Prime(read()) end
    end
    local function schedule()
        if queued then return end
        queued = true
        C_Timer.After(0, safe(function()
            queued = false
            update()
        end, "bag_update"))
    end
    local function nativeChanged()
        bindingsDirty = true
        schedule()
    end
    function Window.ClickBinding(command)
        local input = buttons[command]
        if not input then return false end
        input:Click(CLICK_BUTTON)
        return true
    end
    function Window.Surface() if root then return { root = root, shown = root:IsShown(), theme = appliedTheme } end end
    for _, event in ipairs({ "ContainerFrame.OpenBag", "ContainerFrame.CloseBag" }) do
        EventRegistry:RegisterCallback(event, nativeChanged, events)
    end
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "UPDATE_BINDINGS", "MERCHANT_SHOW", "MERCHANT_CLOSED",
        "BAG_UPDATE_DELAYED", "BAG_CONTAINER_UPDATE", "BAG_NEW_ITEMS_UPDATED", "ITEM_LOCK_CHANGED", "BAG_SLOT_FLAGS_UPDATED",
        "PLAYER_MONEY", "CURRENCY_DISPLAY_UPDATE", "GET_ITEM_INFO_RECEIVED", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED",
        "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
        events:RegisterEvent(event)
    end
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LEAVING_WORLD" then
            ready = false; bindingsDirty = true
            if root then root:Hide() end
            return
        end
        if event == "PLAYER_ENTERING_WORLD" then ready = true; bindingsDirty = true end
        if event == "UPDATE_BINDINGS" or event == "MERCHANT_SHOW" or event == "MERCHANT_CLOSED" then bindingsDirty = true end
        if not root or root:IsShown() or bindingsDirty or event == "PLAYER_REGEN_ENABLED"
            or event == "BAG_UPDATE_DELAYED" or event == "BAG_CONTAINER_UPDATE" then schedule() end
    end)
    settings.Subscribe(function(keys)
        for _, key in ipairs(keys) do
            if key == "bagEnabled" then bindingsDirty = true end
            if key:match("^bag") or key == "theme" or key == "themeAuto" or key == "textSize" then schedule() end
        end
    end)
end
