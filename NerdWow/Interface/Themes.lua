local _, addon = ...
-- Sete temas como dados (Temas.md). Lua puro: cada tema define os tokens de cor da Identidade
-- (Identidade/nerdwow.css, [data-theme]), o brasão, o metal e o aro. Layout e tipografia são iguais em todos.
-- Resolução automática: zona com tema próprio > facção do NPC > Neutro.
-- Brasões de reserva em ordem, quando o do tema não existe no cliente: 132487 é
-- Interface\Icons\INV_BannerPVP_03 (estandarte neutro); 134400 é INV_Misc_QuestionMark.
local Themes = { CREST_RESERVES = { 132487, 134400 } }
addon.DialogueThemes = Themes
-- Ordem dos cartões de tema da Tela 2 (tela-2-configuracoes.html, .tgrid).
Themes.ORDER = { "nerdistorias", "neutral", "quelthalas", "alliance", "horde", "druid", "hunter" }
Themes.NAMES = { nerdistorias = "Nerdistórias", quelthalas = "Quel'Thalas", alliance = "Aliança", horde = "Horda",
    neutral = "Neutro", druid = "Druida", hunter = "Caçador" }
-- Frase de cada cartão de tema da Tela 2.
Themes.NOTES = { nerdistorias = "Vidro e pó de fada", neutral = "Couro e ouro velho", quelthalas = "Carmim e ouro claro",
    alliance = "Azul real e ouro", horde = "Sangue e ferro", druid = "Musgo e ametista", hunter = "Couro curtido e aço" }
-- uiMapID confirmados na UiMap da 12.1.7.71319 (Temas.md).
local zones = {
    quelthalas = { 94, 95, 110, 122, 2393, 2395, 2424, 2432, 2443, 2537, 2565, 2566, 2594, 2605 },
    druid = { 80, 747, 1468 },  -- Clareira da Lua e O Bosque Onírico
    hunter = { 739 },           -- Tenda Tirocerto
}
local maps = {}
for key, list in pairs(zones) do for _, id in ipairs(list) do maps[id] = key end end

-- Tokens comuns: tinta sobre o papel e cores da cena que não mudam por tema.
local shared = {
    night = "07060a", subtitle = "f3e9d2", option = "d8ccb4", muted = "a99d86",
    paperInk = "2a1d12", paperInkStrong = "352416", paperInkSoft = "5a4632", paperInkMuted = "6e5942",
    paperInkFaint = "786148", paperLine = "70412a", paperRule = "9b7b49", paperAlert = "b0281e",
    onSeal = "f7ecd4", rodShine = "f2ddb0", paperGold = "6a4b13",
    -- Bolsa: fundo do espaço, faixa de reagente, moldura e poço das barras, nível do item.
    slot = "2a2018", slotEmpty = "3d2914", reagent = "3f7a4c", meterFrame = "8a6c44", meterWell = "2c1d12",
    itemLevel = "ffe9a8",
    -- Texto da etiqueta do modo de edição sobre o brilho (#10200f).
    onGlow = "10200f",
    white = "ffffff", black = "000000",
}
-- Por tema. Janela (Identidade/nerdwow.css, [data-theme]): couro cover1→cover2, selo, metal a2 (secondary),
-- destaque (accent), brilho (glow), tinta (ink) e o aro da janela do alvo (.rframe: rw* no elite, rc* no raro).
-- Cena e papel (conversa, pergaminho, bolsa e comércio) continuam com paper, paperShade, rod e rodDark do desenho atual.
local definitions = {
    nerdistorias = { cover1 = "302542", cover1Alpha = .42, cover2 = "0d0a14", cover2Alpha = .6,
        seal = "2b9d92", secondary = "c3b4ff", accent = "4bd1c1", glow = "b69bff", ink = "f3eefa", inkSoft = "c5b9d2",
        metalHi = "f4fffc", metal = "b9a8ff", metalLo = "4d3d80", seam = "160e26", seamAlpha = .85,
        rw1 = "ffe6d6", rw2 = "f0b8a2", rw3 = "c690b8", rwa = .8, rc1 = "d6fff0", rc2 = "c3b4ff", rc3 = "9d82ff", rca = .75,
        -- Vidro: as camadas do couro são translúcidas; efeitos do aro (iridescente, costura de luz, estrelas, borda que
        -- gira e pó de fada) nas cores fx do mockup.
        glass = true, glassOpacity = 88, glassFrost = "medium", fx1 = "6ee4b4", fx2 = "b69bff", fx3 = "f6a28c", fx4 = "8cead9",
        paper = "ecdcb8", paperShade = "c9ae7e", rod = "4d3d80", rodDark = "1c1530",
        crestArt = "crestNerdistorias", crestWide = true },
    quelthalas = { cover1 = "5a1420", cover2 = "24080c", seal = "9e2a35", secondary = "e8c46a", accent = "e0a33f",
        glow = "ffd38a", ink = "fff2dc",
        rw1 = "ffe6a6", rw2 = "e8c46a", rw3 = "c2505c", rwa = .55, rc1 = "fff3de", rc2 = "f0d9b8", rc3 = "d88890", rca = .45,
        paper = "ecd9b0", paperShade = "c9a46e", rod = "6a2228", rodDark = "24080c",
        crest = 255126, roundCrest = true, provisional = true },
    alliance = { cover1 = "1e4496", cover2 = "0a1c48", seal = "1e4496", secondary = "e0bc5a", accent = "7fb0f0",
        glow = "8ac4ff", ink = "f4f6fc",
        rw1 = "fff2b8", rw2 = "e0bc5a", rw3 = "5a86d0", rwa = .55, rc1 = "eaf3ff", rc2 = "9cc4f4", rc3 = "4a78c8", rca = .6,
        paper = "ece2c6", paperShade = "c8b48a", rod = "2a56b0", rodDark = "0c1c48",
        crest = 516949 },
    horde = { cover1 = "3a0c0a", cover2 = "0a0404", seal = "8c1414", secondary = "c9a15a", accent = "ff5a3a",
        glow = "ff5a2a", ink = "f8ece0",
        rw1 = "f4c878", rw2 = "c9a15a", rw3 = "a8361c", rwa = .6, rc1 = "ece0d2", rc2 = "b9a796", rc3 = "8c2a1a", rca = .5,
        paper = "e6d0b0", paperShade = "b88a60", rod = "3a3634", rodDark = "0a0606",
        crest = 516953 },
    neutral = { cover1 = "4a2c1a", cover2 = "1e110b", seal = "2f6a58", secondary = "c8a24a", accent = "4fd0a8",
        glow = "d7b45a", ink = "f4ead6",
        rw1 = "ffe6d6", rw2 = "f0b8a2", rw3 = "c690b8", rwa = .8, rc1 = "d6fff0", rc2 = "c3b4ff", rc3 = "9d82ff", rca = .75,
        paper = "ecdcb8", paperShade = "c9ae7e", rod = "7a5a2a", rodDark = "2a1a08",
        crest = 616345, roundCrest = true },
    druid = { cover1 = "1d4a36", cover2 = "081a10", seal = "2a6a4a", secondary = "c9a8ff", accent = "5ee6a8",
        glow = "5ee6a8", ink = "eef6ec",
        rw1 = "eee6a4", rw2 = "a8d890", rw3 = "4fc896", rwa = .6, rc1 = "f1e8ff", rc2 = "c9a8ff", rc3 = "5ee6a8", rca = .6,
        paper = "e6e0c4", paperShade = "b0ac80", rod = "5a3c24", rodDark = "1e120a",
        crest = 1389453, crestCoords = { 0, .90625, 0, .90625 } },
    hunter = { cover1 = "7a401a", cover2 = "2a1206", seal = "4f7a22", secondary = "8aa4c8", accent = "aad372",
        glow = "9cc8ff", ink = "fff4e4",
        rw1 = "f4cc90", rw2 = "c88a4a", rw3 = "6f9434", rwa = .6, rc1 = "e8eff8", rc2 = "8aa4c8", rc3 = "8cb85a", rca = .55,
        paper = "eadab8", paperShade = "c4a478", rod = "8a4a1c", rodDark = "2a1206",
        crest = 1389454, crestCoords = { 0, .8984375, 0, .8984375 } },
}
local function channels(hex)
    return tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
end
-- Mistura dois hex: amount 0 devolve a, 1 devolve b.
function Themes.Mix(a, b, amount)
    local r1, g1, b1 = channels(a)
    local r2, g2, b2 = channels(b)
    local function lerp(x, y) return math.floor(x + (y - x) * amount + .5) end
    return string.format("%02x%02x%02x", lerp(r1, r2), lerp(g1, g2), lerp(b1, b2))
end
-- 0.55.1 (Decisões-confirmadas.md, "Usabilidade e texto"): contraste de leitura pela fórmula do WCAG 2.x, entre duas
-- cores hex. CONTRAST_MIN é o mínimo do texto de exemplo (placeholder) e dos textos secundários.
Themes.CONTRAST_MIN = 4.5
-- Superfície de referência das janelas (cartão do kit: branco a 6,5% sobre o couro claro, a mais clara do vidro) e o
-- fundo dos campos (preto a 38% sobre ela, Window.lua Kit.search). Medir contra a superfície mais clara é o pior caso
-- para texto claro.
Themes.SURFACE_LIGHT, Themes.FIELD_DARK = .065, .38
function Themes.Luminance(hex)
    local r, g, b = channels(hex)
    local function linear(c) c = c / 255; return c <= .04045 and c / 12.92 or ((c + .055) / 1.055) ^ 2.4 end
    return .2126 * linear(r) + .7152 * linear(g) + .0722 * linear(b)
end
function Themes.Contrast(a, b)
    local la, lb = Themes.Luminance(a), Themes.Luminance(b)
    if la < lb then la, lb = lb, la end
    return (la + .05) / (lb + .05)
end
-- Couro claro com o brilho superior dos temas opacos. O vidro usa a superfície de referência do kit.
local function lightCover(t)
    return t.glass and t.cover1 or Themes.Mix(t.cover1, t.glow, .11)
end
function Themes.Surface(t) return Themes.Mix(lightCover(t), "ffffff", Themes.SURFACE_LIGHT) end
function Themes.HeaderBackground(t) return Themes.Mix(lightCover(t), "ffffff", t.glass and .085 or .06) end
function Themes.FieldBackground(t) return Themes.Mix(Themes.Surface(t), "000000", Themes.FIELD_DARK) end
-- A cor clareada (em passos de 5% rumo ao branco) até o contraste mínimo sobre bg; a própria cor quando já basta.
function Themes.Readable(fg, bg, minimum)
    minimum = minimum or Themes.CONTRAST_MIN
    for step = 0, 20 do
        local color = Themes.Mix(fg, "ffffff", step / 20)
        if Themes.Contrast(color, bg) >= minimum then return color end
    end
    return "ffffff"
end
-- Tinta do texto de exemplo dos campos: a tinta secundária, opaca, com contraste mínimo sobre o fundo do campo.
function Themes.HintInk(t) return Themes.Readable(t.inkSoft, Themes.FieldBackground(t)) end
-- Cor que o olho vê: fg com opacidade alpha (0..1) sobre bg.
function Themes.Effective(fg, alpha, bg)
    alpha = math.max(0, math.min(1, tonumber(alpha) or 1))
    return Themes.Mix(bg, fg, alpha)
end
-- color-mix(in srgb, a p, b) do CSS: p de a e o resto de b.
local function cssMix(a, p, b) return Themes.Mix(b, a, p) end
-- Tons derivados, iguais em proporção em todos os temas. Metal e tinta suave seguem as variáveis padrão do
-- nerdwow.css (.screen,.tcard,.doc): --metal-hi = mix(a2 55%, branco), --metal-lo = mix(a2 42%, preto),
-- --seam = mix(a2 30%, preto), --ink-soft = mix(ink 70%, cover1), --tray = mix(cover2 78%, preto). O Nerdistórias declara os seus.
local function derive(result)
    result.paperFooter = Themes.Mix(result.paper, result.paperShade, .3)
    result.paperBox = Themes.Mix(result.paper, "ffffff", .25)
    result.paperDisabled = Themes.Mix(result.paperShade, result.paperInkMuted, .3)
    result.sealDark = Themes.Mix(result.seal, "000000", .55)
    result.sealRim = Themes.Mix(result.secondary, "ffffff", .35)
    result.rodLight = Themes.Mix(result.rod, "ffffff", .45)
    result.metal = result.metal or result.secondary
    result.metalHi = result.metalHi or cssMix(result.secondary, .55, "ffffff")
    result.metalLo = result.metalLo or cssMix(result.secondary, .42, "000000")
    result.seam = result.seam or cssMix(result.secondary, .3, "000000")
    result.seamAlpha = result.seamAlpha or 1
    -- Tintas secundárias opacas, calculadas ao resolver o tema, para as superfícies do kit.
    local surface, header = Themes.Surface(result), Themes.HeaderBackground(result)
    result.inkSoft = Themes.Readable(result.inkSoft or cssMix(result.ink, .7, result.cover1), surface)
    result.inkHeader = Themes.Readable(result.inkSoft, header)
    result.inkClose = Themes.Readable(result.inkHeader, header)
    result.inkCloseHover = Themes.Readable(result.ink, header)
    result.inkGroup = Themes.Readable(cssMix(result.metal, .85, result.ink), surface)
    result.inkNavGroup = Themes.Readable(cssMix(result.metal, .8, result.ink), surface)
    -- Contadores têm superfície própria, opaca, independente da seleção ou do hover atrás deles.
    result.badgeBg = Themes.Mix(surface, result.metal, .18)
    result.inkBadge = Themes.Readable(result.inkSoft, result.badgeBg)
    result.tray = cssMix(result.cover2, .78, "000000")
    result.cover1Alpha = result.cover1Alpha or 1
    result.cover2Alpha = result.cover2Alpha or 1
    return result
end
-- Brasão de arte própria (catálogo BookArt): caminho e recorte do desenho na textura de potência de 2.
local function crestOf(definition)
    local art = definition.crestArt and addon.BookArt and addon.BookArt[definition.crestArt]
    if art then return art.path, { 0, art.u, 0, art.v } end
    return definition.crest, definition.crestCoords
end
-- Lista os brasões declarados por tema para a verificação de recursos do cliente.
function Themes.Crests()
    local result = {}
    for _, key in ipairs(Themes.ORDER) do
        result[#result + 1] = { key = key, crest = (crestOf(definitions[key])) }
    end
    return result
end
function Themes.Exists(key) return definitions[key] ~= nil end
-- Tema fixo das preferências: nil quando o automático está ligado (ou não há escolha válida).
-- Sem themeAuto (preferências parciais), vale o tema declarado.
function Themes.Fixed(preferences)
    if type(preferences) ~= "table" or preferences.themeAuto == true then return nil end
    return definitions[preferences.theme] and preferences.theme or nil
end
-- Chave do tema pela regra: fixo > zona > facção do NPC > Neutro.
function Themes.Key(location, npc, fixed)
    if definitions[fixed] then return fixed end
    local zone = location and maps[location.mapID]
    if zone then return zone end
    if npc and npc.faction == "Alliance" then return "alliance" end
    if npc and npc.faction == "Horde" then return "horde" end
    return "neutral"
end
function Themes.Resolve(location, npc, fixed)
    local key = Themes.Key(location, npc, fixed)
    local result = { key = key, name = Themes.NAMES[key], note = Themes.NOTES[key] }
    for field, value in pairs(shared) do result[field] = value end
    for field, value in pairs(definitions[key]) do
        if type(value) == "table" then
            local list = {}; for index, item in ipairs(value) do list[index] = item end
            result[field] = list
        else result[field] = value end
    end
    local crest, coords = crestOf(definitions[key])
    result.crest = crest
    if coords then result.crestCoords = { coords[1], coords[2], coords[3], coords[4] } end
    return derive(result)
end
