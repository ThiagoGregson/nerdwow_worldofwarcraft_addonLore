local _, addon = ...
-- Único acesso às APIs de arquivo/textura para os brasões dos temas. Um brasão é
-- recusado quando qualquer verificação disponível do cliente o recusa; o selo recebe
-- então a primeira reserva existente, nunca uma textura vazia.
local Art = {}
addon.ThemeArt = Art
local known, reported = {}, {}
local probe
local function plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
local function listed(asset)
    if type(asset) == "number" then return asset > 0 and asset == math.floor(asset) end
    if type(asset) ~= "string" or asset == "" then return false end
    if type(GetFileIDFromPath) == "function" then
        local ok, id = pcall(GetFileIDFromPath, asset)
        if ok then id = plain(id); return type(id) == "number" and id > 0 end
    end
    return true
end
-- SetTexture devolve false quando o cliente não carrega o arquivo; nil não prova ausência.
local function try(texture, asset)
    if known[asset] == false then return false end
    local accepted = listed(asset)
    if accepted then
        local ok, result = pcall(texture.SetTexture, texture, asset)
        accepted = ok and plain(result) ~= false
    end
    known[asset] = accepted
    return accepted
end
local function report(key, asset)
    if reported[key] then return end
    reported[key] = true
    addon.DiagnosticAPI.Record("interface", "theme_crest_missing",
        addon.DiagnosticAPI.Capture("theme_crest_missing: " .. tostring(asset)),
        { stage = "theme_crest", field = "crest." .. tostring(key) })
end
-- Aplica o brasão do tema às texturas indicadas (a primeira é verificada) e devolve o asset usado.
function Art.Apply(textures, theme)
    local first, chosen = textures[1], nil
    if theme and try(first, theme.crest) then chosen = theme.crest
    else
        if theme then report(theme.key, theme.crest) end
        local reserves = addon.DialogueThemes.CREST_RESERVES
        for _, asset in ipairs(reserves) do
            if try(first, asset) then chosen = asset; break end
        end
        -- Última reserva definida mesmo sem confirmação: nunca um selo vazio.
        if not chosen then chosen = reserves[#reserves]; first:SetTexture(chosen) end
    end
    for index = 2, #textures do textures[index]:SetTexture(chosen) end
    -- Recorte do brasão nativo (Temas.md): só quando o asset do próprio tema foi aceito.
    local coords = chosen == (theme and theme.crest) and theme.crestCoords or nil
    for _, texture in ipairs(textures) do
        if coords then texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        else texture:SetTexCoord(0, 1, 0, 1) end
    end
    return chosen
end
-- Verificação de recursos de todos os temas, uma vez por sessão; devolve os que usarão reserva.
function Art.Verify()
    if not probe then
        local frame = CreateFrame("Frame")
        frame:Hide()
        probe = frame:CreateTexture(nil, "BACKGROUND")
    end
    local missing = {}
    for _, entry in ipairs(addon.DialogueThemes.Crests()) do
        if not try(probe, entry.crest) then
            missing[#missing + 1] = entry.key
            report(entry.key, entry.crest)
        end
    end
    probe:SetTexture(nil)
    return missing
end
