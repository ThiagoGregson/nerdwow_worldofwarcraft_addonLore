local _, addon = ...
-- Perfis de interface (Peças-e-Perfis.md). Módulo puro sobre o handle de Settings.
-- Os campos marcados `profile = true` e as posições das peças moram em perfis da conta:
--   NerdWow_Settings.profiles = { [nome] = { values = { campo = valor }, pieces = { [peça] = { x, y } } } }
--   NerdWow_Settings.profileByCharacter = { [GUID do personagem] = nome }
-- A raiz de Settings continua guardando os valores em uso (a cópia de trabalho do perfil ativo):
-- quem lê configurações não muda. Trocar de perfil aplica os valores dele de uma vez.
local Profiles = { DEFAULT = "Padrão", MAX = 20, NAME_MAX = 32, CODE_VERSION = 1, CODE_MAX = 4096 }
addon.Profiles = Profiles

-- Perfis prontos do livro aprovado na 0.19.0 (a página Perfis da Tela 2 nova, tela-2-configuracoes.html,
-- section.cw-page[data-page="perfis"], não tem perfis prontos). Cada um aplica só as chaves que já existem;
-- um perfil pronto sem nenhuma chave existente fica "em breve".
Profiles.PRESETS = {
    { id = "default", title = "Padrão", description = "Como o NerdWow vem.", values = {} },
    { id = "compact", title = "Compacto", description = "Tudo um pouco menor, para ver mais do mundo.",
        values = { interfaceScale = 90 } },
    { id = "clean", title = "Tela limpa", description = "Só o essencial, com mais do mundo aparecendo atrás das peças.",
        values = { pieceAlpha = 60 } },
    { id = "healer", title = "Curandeiro em grupo", description = "Cartões e grupo maiores, duas linhas de ações e menos notificações.",
        values = {} },
}

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
local function trim(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end

-- Nome válido: 1 a 32 bytes, sem caracteres de controle nem os separadores do código.
function Profiles.ValidName(name)
    if type(name) ~= "string" then return nil, "profile_name_invalid" end
    name = trim(name)
    if name == "" or #name > Profiles.NAME_MAX or name:find("[%c:;=@|]") then return nil, "profile_name_invalid" end
    return name
end

-- Valores conhecidos de um perfil salvo: só campos de perfil com valor válido.
local function cleanValues(values)
    local result = {}
    if type(values) ~= "table" then return result end
    for _, key in ipairs(addon.Settings.ProfileFields()) do
        if values[key] ~= nil and addon.Settings.Validate(key, values[key]) then result[key] = values[key] end
    end
    return result
end
local function defaults()
    local result = {}
    for _, key in ipairs(addon.Settings.ProfileFields()) do result[key] = addon.Settings.Describe(key).default end
    return result
end
-- Perfil completo: padrão de cada campo, coberto pelos valores salvos.
local function complete(values)
    local result = defaults()
    for key, value in pairs(cleanValues(values)) do result[key] = value end
    return result
end

-- Migração aditiva (esquema continua 1): sem perfis, as configurações atuais viram o perfil Padrão.
-- Perfis corrompidos são descartados um a um; o Padrão sempre existe.
function Profiles.Migrate(root)
    if type(root) ~= "table" then return end
    local profiles = type(root.profiles) == "table" and root.profiles or nil
    local clean = {}
    if profiles then
        for name, profile in pairs(profiles) do
            local valid = Profiles.ValidName(name)
            if valid == name and type(profile) == "table" then
                clean[name] = { values = addon.OrganizerSettings.LegacyValues(profile.values,cleanValues(profile.values)),
                    pieces = addon.Pieces.Clean(profile.pieces) }
                local current = clean[name]
                -- Antes da 0.81.0 as duas janelas usavam uma escolha comum à conta.
                for _,key in ipairs({"playerFrameEnabled","targetFrameEnabled"}) do
                    if current.values[key]==nil and type(root[key])=="boolean" then current.values[key]=root[key] end
                end
                current.cornerSeen, current.cornerPending = addon.Corners.Introduce(current.values, profile.cornerSeen, profile.cornerPending)
            end
        end
    end
    if not clean[Profiles.DEFAULT] then
        local values = {}
        for _, key in ipairs(addon.Settings.ProfileFields()) do values[key] = root[key] end
        clean[Profiles.DEFAULT] = { values = addon.OrganizerSettings.LegacyValues(root,cleanValues(values)), pieces = {} }
        local current = clean[Profiles.DEFAULT]
        current.cornerSeen, current.cornerPending = addon.Corners.Introduce(current.values)
    end
    root.profiles = clean
    local map = {}
    if type(root.profileByCharacter) == "table" then
        for character, name in pairs(root.profileByCharacter) do
            if type(character) == "string" and type(name) == "string" and clean[name] then map[character] = name end
        end
    end
    root.profileByCharacter = map
    local bySpec = {}
    if type(root.specByCharacter) == "table" then
        for key,options in pairs(root.specByCharacter) do
            if type(key)=="string" and type(options)=="table" then
                local record = {enabled=options.enabled==true,notice=options.notice~=false,links={}}
                if type(options.links)=="table" then
                    for id,name in pairs(options.links) do
                        if type(id)=="number" and id>0 and id%1==0 and clean[name] then
                            record.links[id]=name
                        end
                    end
                end
                bySpec[key]=record
            end
        end
    end
    root.specByCharacter=bySpec
end

-- Soma de verificação do código: detecta colagem cortada ou alterada (não é segurança).
local function checksum(text)
    local sum = 0
    for index = 1, #text do sum = (sum * 31 + text:byte(index)) % 65536 end
    return string.format("%04x", sum)
end
local function number(value)
    local text = string.format("%.3f", value):gsub("0+$", ""):gsub("%.$", "")
    if text == "-0" then text = "0" end
    return text
end

-- Código do layout: "NW1:" + pares "campo=valor" e "@peça=x,y" separados por ";" + ":" + soma.
-- Só texto, lido com padrões de string; nada do conteúdo é executado.
function Profiles.Encode(values, pieces)
    local parts = {}
    for _, key in ipairs(addon.Settings.ProfileFields()) do
        local value = values[key]
        if key=="chatWords" then value=nil end
        if type(value) == "boolean" then parts[#parts + 1] = key .. "=" .. (value and "1" or "0")
        elseif type(value) == "number" then parts[#parts + 1] = key .. "=" .. number(value)
        elseif type(value) == "string" and value:match("^[%w_]+$") then parts[#parts + 1] = key .. "=" .. value end
    end
    local clean, ids = addon.Pieces.Clean(pieces), {}
    for id in pairs(clean) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local entry = clean[id]
        if entry.x or entry.y then parts[#parts + 1] = "@" .. id .. "=" .. number(entry.x or 0) .. "," .. number(entry.y or 0) end
    end
    local body = table.concat(parts, ";")
    return "NW" .. Profiles.CODE_VERSION .. ":" .. body .. ":" .. checksum(body)
end

-- Leitura do código colado. Devolve values, pieces ou nil e o motivo:
-- code_empty, code_invalid (não é do NerdWow ou está malformado), code_version (versão mais nova),
-- code_damaged (soma não confere: cortado ou alterado).
function Profiles.Decode(code)
    if type(code) ~= "string" then return nil, "code_invalid" end
    code = trim(code)
    if code == "" then return nil, "code_empty" end
    if #code > Profiles.CODE_MAX then return nil, "code_invalid" end
    local version, body, sum = code:match("^NW(%d+):(.*):(%x%x%x%x)$")
    if not version then return nil, "code_invalid" end
    version = tonumber(version)
    if version > Profiles.CODE_VERSION then return nil, "code_version" end
    if version < 1 then return nil, "code_invalid" end
    if checksum(body) ~= sum:lower() then return nil, "code_damaged" end
    local values, pieces, count = {}, {}, 0
    for entry in (body .. ";"):gmatch("([^;]*);") do
        if entry ~= "" then
            count = count + 1
            if count > 200 then return nil, "code_invalid" end
            local piece, x, y = entry:match("^@([%a][%w_]*)=(%-?%d+%.?%d*),(%-?%d+%.?%d*)$")
            if piece then
                x, y = tonumber(x), tonumber(y)
                if not x or not y or math.abs(x) > addon.Pieces.SIZE_LIMIT or math.abs(y) > addon.Pieces.LIMIT then return nil, "code_invalid" end
                pieces[piece] = { x = x, y = y }
            else
                local key, raw = entry:match("^([%a][%w_]*)=([%w_%.%-]+)$")
                if not key then return nil, "code_invalid" end
                local spec = addon.Settings.Describe(key)
                -- Campo desconhecido (de uma versão mais nova ou que saiu): ignorado, sem falhar.
                if spec and spec.profile and key~="chatWords" then
                    local value
                    if spec.type == "boolean" then
                        if raw == "1" then value = true elseif raw == "0" then value = false end
                    elseif spec.type == "number" then value = tonumber(raw)
                    else value = raw end
                    if value == nil or not addon.Settings.Validate(key, value) then return nil, "code_invalid" end
                    values[key] = value
                end
            end
        end
    end
    return values, addon.Pieces.Clean(pieces)
end

-- handle: Settings handle aberto sobre `root` (já migrada por Profiles.Migrate).
function Profiles.Open(root, handle, adapter)
    Profiles.Migrate(root)
    local active, character, characterName = Profiles.DEFAULT, nil, nil
    local applying = false
    local m = {}
    local specs, currentID, pending = {}, nil, nil
    adapter = adapter or {}
    local function locked() return adapter.Locked and adapter.Locked() end
    local function preferences() return root.specByCharacter[character] end
    local function automatic()
        local record = preferences()
        return record and record.enabled or false
    end
    local function options()
        if not preferences() then root.specByCharacter[character]={enabled=false,notice=true,links={}} end
        return preferences()
    end
    local function profile(name) return root.profiles[name] end
    local function count()
        local total = 0
        for _ in pairs(root.profiles) do total = total + 1 end
        return total
    end
    -- Mantém o perfil ativo igual à cópia de trabalho quando um campo de perfil muda por qualquer via.
    handle.Subscribe(function(keys)
        if applying then return end
        local current = profile(active)
        if not current then return end
        for _, key in ipairs(keys) do
            local spec = addon.Settings.Describe(key)
            if spec and spec.profile then current.values[key] = handle.Read(key) end
        end
    end)
    local function apply(name)
        local current = profile(name)
        if not current then return nil, "profile_unknown" end
        active = name
        if character then root.profileByCharacter[character] = name end
        applying = true
        local ok, code = handle.Apply(complete(current.values),true)
        applying = false
        if not ok then return nil, code end
        current.values = addon.OrganizerSettings.LegacyValues(current.values,complete(current.values))
        handle.Emit({ "pieces", "profile" })
        return true
    end
    function m.Active() return active end
    function m.SpecState()
        local record = preferences()
        return {enabled=automatic(),notice=not record or record.notice,links=copy(record and record.links or {}),
            specs=copy(specs),current=currentID,pending=pending,bound=character~=nil}
    end

    local function reconcile()
        local record = preferences()
        local destination = automatic() and currentID and record.links[currentID]
        if not profile(destination) or destination == active then destination=nil end
        local previous = pending
        pending = locked() and destination or nil
        if destination and not pending then
            local ok,code = apply(destination)
            if not ok then return nil,code end
            if record.notice and adapter.Notify then adapter.Notify(destination) end
        elseif previous ~= pending then
            handle.Emit({"profileSpec"})
        end
        return true
    end

    function m.ObserveSpecs(list,id)
        specs,currentID = list or {},id
        return reconcile()
    end
    function m.SetAutomatic(value)
        if not character or type(value)~="boolean" or locked() then return nil,"option_disabled" end
        options().enabled=value
        return reconcile()
    end
    function m.SetNotice(value)
        if not character or type(value)~="boolean" or locked() then return nil,"option_disabled" end
        options().notice=value
        return true
    end
    function m.LinkSpec(id,name)
        if not character or locked() or not automatic() then return nil,"option_disabled" end
        local known=false
        for _,spec in ipairs(specs) do if spec.id==id then known=true end end
        if not known or (name~="" and not profile(name)) then return nil,"profile_unknown" end
        options().links[id]=name~="" and name or nil
        return reconcile()
    end
    function m.AnnounceCorners(notify)
        local pending = profile(active).cornerPending
        for _, spec in ipairs(addon.Corners.BUTTONS) do
            if pending[spec.id] and notify(spec.title) then pending[spec.id] = nil end
        end
    end
    function m.List()
        local names = {}
        for name in pairs(root.profiles) do if name ~= Profiles.DEFAULT then names[#names + 1] = name end end
        table.sort(names)
        table.insert(names, 1, Profiles.DEFAULT)
        return names
    end
    function m.Character() return characterName end
    -- Liga o personagem (GUID e nome para exibição): aplica o perfil dele ou o Padrão da conta.
    function m.Bind(key, name)
        if type(key) ~= "string" or key == "" then return nil, "profile_character" end
        if locked() then return nil,"option_disabled" end
        specs,currentID,pending = {},nil,nil
        character, characterName = key, type(name) == "string" and name ~= "" and name or nil
        local mapped = root.profileByCharacter[key]
        return apply(mapped and profile(mapped) and mapped or Profiles.DEFAULT)
    end
    function m.Use(name)
        if automatic() or locked() then return nil,"option_disabled" end
        if not profile(name) then return nil, "profile_unknown" end
        return apply(name)
    end
    -- Perfil próprio: um perfil com o nome do personagem, copiado do que está em uso.
    function m.IsOwn() return characterName ~= nil and active == characterName end
    function m.Own()
        if automatic() or locked() then return nil,"option_disabled" end
        if not characterName then return nil, "profile_character" end
        local name = Profiles.ValidName(characterName)
        if not name then return nil, "profile_name_invalid" end
        if not profile(name) then
            if count() >= Profiles.MAX then return nil, "profile_limit" end
            local current = profile(active)
            root.profiles[name] = { values = complete(current.values), pieces = copy(current.pieces),
                cornerSeen = copy(current.cornerSeen), cornerPending = {} }
        end
        return apply(name)
    end
    function m.Shared() return m.Use(Profiles.DEFAULT) end
    local function unique(base)
        local name, index = base, 2
        while profile(name) do
            local suffix = " " .. index
            name = base:sub(1, Profiles.NAME_MAX - #suffix) .. suffix; index = index + 1
        end
        return name
    end
    -- Novo perfil com os padrões; nome livre ou "Perfil N".
    function m.Create(name)
        if automatic() or locked() then return nil,"option_disabled" end
        if count() >= Profiles.MAX then return nil, "profile_limit" end
        local valid, code = Profiles.ValidName(name or "Perfil")
        if not valid then return nil, code end
        valid = unique(valid)
        local values = defaults()
        local seen, pending = addon.Corners.Introduce(values)
        root.profiles[valid] = { values = values, pieces = {}, cornerSeen = seen, cornerPending = pending }
        return apply(valid)
    end
    function m.Copy(name)
        if automatic() or locked() then return nil,"option_disabled" end
        if count() >= Profiles.MAX then return nil, "profile_limit" end
        local valid, code = Profiles.ValidName(name or (active .. " (cópia)"))
        if not valid then return nil, code end
        valid = unique(valid)
        local current = profile(active)
        root.profiles[valid] = { values = complete(current.values), pieces = copy(current.pieces),
            cornerSeen = copy(current.cornerSeen), cornerPending = {} }
        return apply(valid)
    end
    function m.Rename(name)
        if active == Profiles.DEFAULT then return nil, "profile_default" end
        local valid, code = Profiles.ValidName(name)
        if not valid then return nil, code end
        if valid == active then return true end
        if profile(valid) then return nil, "profile_exists" end
        root.profiles[valid], root.profiles[active] = root.profiles[active], nil
        for key, mapped in pairs(root.profileByCharacter) do if mapped == active then root.profileByCharacter[key] = valid end end
        for _,record in pairs(root.specByCharacter) do
            for id,mapped in pairs(record.links) do if mapped==active then record.links[id]=valid end end
        end
        if pending==active then pending=valid end
        if characterName == active then characterName = valid end
        active = valid
        handle.Emit({ "profile" })
        return true
    end
    -- Apagar o perfil em uso: quem o usava volta ao Padrão. O Padrão não se apaga.
    function m.Delete()
        if locked() then return nil,"option_disabled" end
        if active == Profiles.DEFAULT then return nil, "profile_default" end
        local removed = active
        root.profiles[removed] = nil
        for key, mapped in pairs(root.profileByCharacter) do if mapped == removed then root.profileByCharacter[key] = nil end end
        for _,record in pairs(root.specByCharacter) do
            for id,mapped in pairs(record.links) do if mapped==removed then record.links[id]=nil end end
        end
        if pending==removed then pending=nil end
        return apply(Profiles.DEFAULT)
    end
    -- Restaurar: o perfil em uso volta aos padrões, posições incluídas.
    function m.Restore()
        if locked() then return nil,"option_disabled" end
        local current = profile(active)
        current.values, current.pieces = addon.OrganizerSettings.LegacyValues(current.values,defaults()), {}
        return apply(active)
    end
    function m.Presets()
        local result = {}
        for _, preset in ipairs(Profiles.PRESETS) do
            local item = copy(preset)
            local known = 0
            for key in pairs(preset.values) do if addon.Settings.Describe(key) then known = known + 1 end end
            item.available = preset.id == "default" or known > 0
            result[#result + 1] = item
        end
        return result
    end
    -- Perfil pronto: padrões do perfil (tema mantido) + chaves do pronto que existem; posições voltam.
    function m.Preset(id)
        if locked() then return nil,"option_disabled" end
        for _, preset in ipairs(m.Presets()) do
            if preset.id == id then
                if not preset.available then return nil, "profile_preset_soon" end
                local current = profile(active)
                local values = defaults()
                values.theme, values.themeAuto = current.values.theme, current.values.themeAuto
                for key, value in pairs(preset.values) do
                    if addon.Settings.Describe(key) and addon.Settings.Validate(key, value) then values[key] = value end
                end
                current.values, current.pieces = addon.OrganizerSettings.LegacyValues(current.values,cleanValues(values)), {}
                return apply(active)
            end
        end
        return nil, "profile_preset_unknown"
    end
    function m.Pieces() return copy(profile(active).pieces) end
    function m.SetPieces(layout)
        profile(active).pieces = addon.Pieces.Clean(layout)
        handle.Emit({ "pieces" })
        return true
    end
    function m.Export()
        local current = profile(active)
        return Profiles.Encode(complete(current.values), current.pieces)
    end
    -- Importar: valida tudo antes; só então aplica valores e posições ao perfil em uso.
    function m.Import(code)
        if locked() then return nil,"option_disabled" end
        local values, pieces = Profiles.Decode(code)
        if not values then return nil, pieces end
        local current = profile(active)
        local merged = complete(current.values)
        for key, value in pairs(values) do merged[key] = value end
        -- Código de antes da 0.86.0 com o chat arrastado: a posição ainda é a do lugar padrão antigo (ChatUI converte).
        if pieces.chatWindow and values.chatPlaced==nil then merged.chatPlaced = false end
        current.values, current.pieces = addon.OrganizerSettings.LegacyValues(current.values,merged), pieces
        return apply(active)
    end
    return m
end
