local _, addon = ...
-- Troca da bolsa do jogo pela aba Bolsas da janela Bolsas e profissões (0.53.0; Dev/Bolsa-e-Comércio.md, "Substituição
-- da bolsa"). Com "Substituir a bolsa do jogo" ligada (bagEnabled):
--   * B e os atalhos de bolsa (OPENALLBAGS, TOGGLEBACKPACK, TOGGLEBAG1-4, TOGGLEREAGENTBAG1) são sobrepostos por botões
--     do NerdWow (SetOverrideBindingClick, só fora de combate; valem também em combate);
--   * ganchos posteriores (hooksecurefunc) nas funções de bolsa da Blizzard: a janela abre quando o jogo abre as bolsas
--     (botões da barra, vendedor, banco, correio) e fecha quando o jogo fecha as que ele mesmo abriu. A troca abre e
--     fecha pelo evento (o TradeFrame não chama OpenAllBags). Nenhuma função da Blizzard é sobrescrita nem chamada;
--   * as bolsas padrão (ContainerFrameCombinedBags e ContainerFrame1-13) ficam num pai escondido (SetParent, fora de
--     combate): o estado delas continua o do jogo, só não aparecem. Desligar a opção devolve os pais originais
--     (no fim do combate, se for o caso) e as teclas, e o jogo volta à bolsa padrão da Blizzard.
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
local OPENERS = { "OpenAllBags", "OpenBackpack", "OpenBag" }
local CLOSERS = { "CloseAllBags", "CloseBackpack", "CloseBag" }
local TOGGLES = { "ToggleAllBags", "ToggleBackpack", "ToggleBag" }
local st = { buttons = {}, parents = {}, muted = {}, hidden = false, owner = nil, pendingRestore = false }
-- 0.54.0 (Dev/Medição-de-desempenho.md, "Bolsa"): escondidas, as bolsas padrão ainda recebiam eventos registrados no
-- OnLoad (missões e contêineres: QUEST_ACCEPTED e UNIT_QUEST_LOG_CHANGED chamam UpdateIfShown, que vê IsShown()
-- verdadeiro com o pai escondido e refaz a bolsa inteira). Enquanto escondidas, esses eventos são desligados
-- (UnregisterEvent, fora de combate) e religados exatamente como estavam ao devolver a bolsa padrão. BAG_OPEN e
-- BAG_CLOSED ficam: são o caminho do jogo para abrir e fechar as bolsas, que os ganchos acompanham.
Window.MUTED_EVENTS = {
    "QUEST_ACCEPTED", "UNIT_QUEST_LOG_CHANGED", "BAG_CONTAINER_UPDATE", "BAG_UPDATE", "BAG_UPDATE_DELAYED",
    "BAG_UPDATE_COOLDOWN", "ITEM_LOCK_CHANGED", "INVENTORY_SEARCH_UPDATE", "BAG_NEW_ITEMS_UPDATED",
    "BAG_SLOT_FLAGS_UPDATED", "PLAYER_MONEY", "UNIT_INVENTORY_CHANGED", "PLAYER_SPECIALIZATION_CHANGED",
    "DISPLAY_SIZE_CHANGED", "BAG_OVERFLOW_WITH_FULL_INVENTORY", "ACCOUNT_MONEY", "TOKEN_AUCTION_SOLD",
}

local function G(name) return rawget(_G, name) end
local function combat() local f = G("InCombatLockdown"); return f == nil or f() == true end
local function bags() return addon.BagsWindowUI end

function Window.CheckBindings(enabled)
    local getKey, getAction = G("GetBindingKey"), G("GetBindingAction")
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

function Window.Enabled() return st.settings ~= nil and st.settings.Read("bagEnabled") ~= false end

-- Abrir e fechar a aba Bolsas (também em combate: só mostra e esconde).
function Window.Open(owner)
    local ui = bags()
    if not ui then return false end
    local was = ui.IsShown()
    local ok = ui.Toggle(true, "bags")
    if ok and not was then st.owner = owner end
    return ok
end
function Window.Close(owner)
    local ui = bags()
    if not ui or not ui.IsShown() then return true end
    -- Como no jogo: o vendedor, o banco ou o correio só fecham a janela que eles mesmos abriram.
    if owner ~= nil and owner ~= st.owner then return false end
    st.owner = nil
    return ui.Toggle(false)
end
function Window.Toggle()
    local ui = bags()
    if not ui then return false end
    if ui.IsShown() then return Window.Close() end
    return Window.Open()
end
-- Botão de atalho (cantos e testes).
function Window.ClickBinding(command)
    local input = st.buttons[command]
    if input then input:Click(CLICK_BUTTON); return true end
    if Window.Enabled() then return Window.Toggle() end
    return false
end

-- Bolsas padrão escondidas ------------------------------------------------------------------------------------------
local function hideNative()
    if combat() then return st.hidden end
    st.holder = st.holder or CreateFrame("Frame", nil, UIParent)
    st.holder:Hide()
    for _, name in ipairs(addon.NativeBags.NAMES) do
        local frame = G(name)
        if name ~= addon.NativeBags.REPLACEMENT and type(frame) == "table" and frame.GetParent and frame.SetParent then
            if st.parents[name] == nil then st.parents[name] = frame:GetParent() or false end
            if frame:GetParent()~=st.holder then frame:SetParent(st.holder) end
            if type(frame.IsEventRegistered) == "function" and type(frame.UnregisterEvent) == "function" then
                local muted = st.muted[name] or {}
                for _, event in ipairs(Window.MUTED_EVENTS) do
                    if frame:IsEventRegistered(event) then
                        frame:UnregisterEvent(event)
                        muted[#muted + 1] = event
                    end
                end
                st.muted[name] = muted
            end
        end
    end
    st.hidden = true
    return true
end
local function restoreNative()
    if not st.hidden then return true end
    if combat() then st.pendingRestore = true; return false end
    for name, parent in pairs(st.parents) do
        local frame = G(name)
        if frame and frame.SetParent then frame:SetParent(parent or UIParent) end
        for _, event in ipairs(st.muted[name] or {}) do
            if frame and frame.RegisterEvent then frame:RegisterEvent(event) end
        end
    end
    st.parents, st.muted, st.hidden, st.pendingRestore = {}, {}, false, false
    return true
end
-- Eventos desligados por quadro padrão escondido (autoteste e testes): { [nome] = { evento, ... } }.
function Window.MutedEvents()
    local copy = {}
    for name, list in pairs(st.muted) do copy[name] = { unpack(list) } end
    return copy
end
function Window.NativeHidden()
    for _, name in ipairs(addon.NativeBags.NAMES) do
        local frame = G(name)
        if name ~= addon.NativeBags.REPLACEMENT and type(frame) == "table" and frame.IsVisible and frame:IsVisible() then return false end
    end
    return st.hidden
end

-- Atalhos -----------------------------------------------------------------------------------------------------------
-- Botões que recebem as teclas: nascem na primeira aplicação (entrada no mundo, fora de combate), não no carregamento.
local function ensureButtons()
    if st.buttons.OPENALLBAGS then return true end
    if combat() or not G("CreateFrame") then return false end
    for _, binding in ipairs(BINDINGS) do
        local command = binding[1]
        local input = CreateFrame("Button", NAME .. command, UIParent)
        input:RegisterForClicks("LeftButtonUp")
        input:SetScript("OnClick", function()
            local ok, fault = addon.DiagnosticAPI.Try(Window.Toggle)
            if not ok then addon.DiagnosticAPI.Record("interface", "bag_window_failed", fault, { stage = "bag_binding" }) end
        end)
        st.buttons[command] = input
    end
    return true
end
local function refreshBindings()
    if combat() or not st.events or not G("SetOverrideBindingClick") then return false end
    ClearOverrideBindings(st.events)
    if not Window.Enabled() then return true end
    if not ensureButtons() then return false end
    for _, binding in ipairs(BINDINGS) do
        local command = binding[1]
        for _, key in ipairs({ GetBindingKey(command) }) do
            SetOverrideBindingClick(st.events, false, key, NAME .. command, CLICK_BUTTON)
        end
    end
    return true
end
local function apply()
    if combat() then st.dirty = true; return end
    st.dirty = false
    if Window.Enabled() then hideNative() else restoreNative(); Window.Close() end
    refreshBindings()
end
Window.Apply = apply

-- Ganchos posteriores: o jogo abriu ou fechou as bolsas dele (escondidas): a janela segue.
local function opened(frame)
    if not Window.Enabled() then return end
    if not combat() then hideNative() else st.dirty=true end
    Window.Open(frame)
end
local function closed(frame)
    if not Window.Enabled() then return end
    Window.Close(frame)
end
local function toggled()
    if not Window.Enabled() then return end
    local open = G("IsAnyBagOpen")
    if type(open) == "function" and open() then Window.Open() else Window.Close() end
end
local function hook()
    if st.hooked or not G("hooksecurefunc") then return end
    st.hooked = true
    local function safe(fn, stage)
        return function(...)
            local ok, fault = addon.DiagnosticAPI.Try(fn, ...)
            if not ok then addon.DiagnosticAPI.Record("interface", "bag_window_failed", fault, { stage = stage }) end
        end
    end
    for _, name in ipairs(OPENERS) do
        if type(G(name)) == "function" then hooksecurefunc(name, addon.Performance.Wrap("BagWindow.hook."..name,safe(function(frame) opened(type(frame) == "table" and frame or nil) end, "bag_open"))) end
    end
    for _, name in ipairs(CLOSERS) do
        if type(G(name)) == "function" then hooksecurefunc(name, addon.Performance.Wrap("BagWindow.hook."..name,safe(function(frame) closed(type(frame) == "table" and frame or nil) end, "bag_close"))) end
    end
    for _, name in ipairs(TOGGLES) do
        if type(G(name)) == "function" then hooksecurefunc(name, addon.Performance.Wrap("BagWindow.hook."..name,safe(toggled, "bag_toggle"))) end
    end
end

-- options.Pieces fica por compatibilidade (a peça da janela é a de Integration/AccountItems.lua).
function Window.Initialize(settings, options)
    st.settings = settings
    -- Sem a API de contêineres, de atalhos ou de ganchos (cliente sem bolsas), a bolsa do jogo fica como está.
    if not G("CreateFrame") or not G("SetOverrideBindingClick") or not G("EventRegistry")
        or not (addon.BagAPI and addon.BagAPI.Available()) then return end
    local events = CreateFrame("Frame")
    st.events = events
    hook()
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_BINDINGS", "PLAYER_REGEN_ENABLED", "TRADE_SHOW", "TRADE_CLOSED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", addon.Performance.Wrap("BagWindow.OnEvent",function(_, event)
        if event == "TRADE_SHOW" then if Window.Enabled() then Window.Open("trade") end; return end
        if event == "TRADE_CLOSED" then if Window.Enabled() then Window.Close("trade") end; return end
        if event == "PLAYER_REGEN_ENABLED" and not st.dirty and not st.pendingRestore then return end
        apply()
    end))
    settings.Subscribe(function(keys)
        for _, key in ipairs(keys) do if key == "bagEnabled" then apply(); return end end
    end)
end

function Window.Surface()
    local ui = bags()
    local surface = ui and ui.Surface() or {}
    return { root = surface.root, shown = surface.shown == true, theme = surface.theme, hidden = st.hidden, owner = st.owner }
end
