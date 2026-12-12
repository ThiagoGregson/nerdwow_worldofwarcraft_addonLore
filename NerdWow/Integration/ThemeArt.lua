local _, addon = ...
-- Único acesso às APIs de arquivo/textura para os brasões dos temas. Um brasão é recusado quando uma
-- verificação capaz de provar a ausência o recusa; o selo recebe então a primeira reserva existente,
-- nunca uma textura vazia.
local Art = {}
addon.ThemeArt = Art
-- Só a aceitação fica guardada. Uma recusa pode ser passageira (arquivo do addon ainda não indexado na tela
-- de carregamento, entrada direta numa instância) e é tentada de novo na próxima aplicação.
local known, reported, pending = {}, {}, {}
local probe
local function plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
-- Arquivo solto de addon: o cliente não o tem no índice CASC. GetFileIDFromPath devolve nil antes do primeiro
-- uso e um ID local negativo depois (FileDataID negativo = arquivo local, warcraft.wiki.gg/wiki/FileID).
local function addonFile(asset)
    return asset:gsub("/", "\\"):lower():find("^interface\\addons\\") ~= nil
end
-- true: o cliente conhece o arquivo; false: recusado de forma definitiva; nil: só o SetTexture decide.
local function listed(asset)
    if type(asset) == "number" then return asset > 0 and asset == math.floor(asset) end
    if type(asset) ~= "string" or asset == "" then return false end
    if addonFile(asset) then return nil end
    if type(GetFileIDFromPath) == "function" then
        local ok, id = pcall(GetFileIDFromPath, asset)
        if ok then id = plain(id); return type(id) == "number" and id ~= 0 end
    end
    return nil
end
-- SetTexture devolve false quando o cliente não carrega o arquivo; nil não prova ausência.
local function try(texture, asset)
    if known[asset] then
        texture:SetTexture(asset)
        return true
    end
    local accepted = listed(asset) ~= false
    if accepted then
        local ok, result = pcall(texture.SetTexture, texture, asset)
        accepted = ok and plain(result) ~= false
    end
    if accepted then known[asset] = true end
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
local function probeTexture()
    if not probe then
        local frame = CreateFrame("Frame")
        frame:Hide()
        probe = frame:CreateTexture(nil, "BACKGROUND")
    end
    return probe
end
-- Verificação de recursos de todos os temas no carregamento do addon. Uma recusa ainda não é registrada: fica
-- pendente até Art.Confirm, depois da tela de carregamento. Devolve os temas pendentes.
function Art.Verify()
    local texture, missing = probeTexture(), {}
    for _, entry in ipairs(addon.DialogueThemes.Crests()) do
        if not try(texture, entry.crest) then
            missing[#missing + 1] = entry.key
            pending[entry.key] = entry.crest
        end
    end
    texture:SetTexture(nil)
    return missing
end
-- Segunda tentativa, no primeiro PLAYER_ENTERING_WORLD: só o que continua recusado vai para o diagnóstico.
function Art.Confirm()
    local texture, missing = probeTexture(), {}
    for _, entry in ipairs(addon.DialogueThemes.Crests()) do
        if pending[entry.key] then
            pending[entry.key] = nil
            if not try(texture, entry.crest) then
                missing[#missing + 1] = entry.key
                report(entry.key, entry.crest)
            end
        end
    end
    texture:SetTexture(nil)
    return missing
end
