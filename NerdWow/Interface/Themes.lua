local _, addon = ...
-- Seis temas como dados (Temas.md). Lua puro: cada tema define os tokens de cor dos mockups
-- aprovados, o brasão, o selo e o tom do papel. Layout e tipografia são iguais em todos.
-- Resolução automática: zona com tema próprio > facção do NPC > Neutro.
-- Brasões de reserva em ordem, quando o do tema não existe no cliente: 132487 é
-- Interface\Icons\INV_BannerPVP_03 (estandarte neutro); 134400 é INV_Misc_QuestionMark.
local Themes = { CREST_RESERVES = { 132487, 134400 } }
addon.DialogueThemes = Themes
Themes.ORDER = { "quelthalas", "alliance", "horde", "neutral", "druid", "hunter" }
Themes.NAMES = { quelthalas = "Quel'Thalas", alliance = "Aliança", horde = "Horda", neutral = "Neutro",
    druid = "Druida", hunter = "Caçador" }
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
    -- Livro de Configurações (livro aprovado na 0.19.0, .cfg): fios rgba(80,50,20) e bordas rgba(60,35,15) com a
    -- opacidade de cada regra; pino do interruptor; texto da etiqueta do modo de edição (#10200f).
    bookLine = "503214", bookLineDark = "3c230f", knobLight = "f3e9d2", knobDark = "b7a27c", onGlow = "10200f",
    white = "ffffff", black = "000000",
}
-- Capa e papel do livro, de .cfg[data-theme] (livro aprovado na 0.19.0): couro cover1→cover2 a 160°,
-- selo e papel próprios do livro (a conversa, o pergaminho, a bolsa e o vendedor seguem com seal/paper).
-- Aros da capa: 2px na cor do aro (a2 a 55%), 5px de preto e 1px de a2 a 25%; a Horda troca por cinza 6a625c,
-- preto a 45% e a faixa vermelha 8c1414. Quel'Thalas não tem .cfg: capa = panel/panel2, como Druida e Aliança.
local books = {
    quelthalas = { cover1 = "5a1420", cover2 = "24080c", bookSeal = "9e2a35", bookPaper = "ecd9b0", bookPaperShade = "c9a46e" },
    alliance = { cover1 = "1e4496", cover2 = "0a1c48", bookSeal = "1e4496", bookPaper = "eee4cc", bookPaperShade = "c8b48a",
        ornament = "frame" },
    horde = { cover1 = "3a0c0a", cover2 = "0a0404", bookSeal = "9a1a14", bookPaper = "e8d6bc", bookPaperShade = "c49e7e",
        ornament = "spikes", coverRim = "6a625c", coverRimAlpha = 1, coverInset = .45, coverBand = "8c1414" },
    neutral = { cover1 = "4a2c1a", cover2 = "1e110b", bookSeal = "2f6a58", bookPaper = "ecdcb8", bookPaperShade = "c9ae7e",
        ornament = "rivets" },
    druid = { cover1 = "1d4a36", cover2 = "081a10", bookSeal = "2a6a4a", bookPaper = "e6e0c4", bookPaperShade = "b8b48a",
        ornament = "vine" },
    hunter = { cover1 = "7a401a", cover2 = "2a1206", bookSeal = "4f7a22", bookPaper = "eadab8", bookPaperShade = "c4a478",
        ornament = "rivets" },
}
-- Por tema. Cena e papel vêm do mockup-dialogo.html (a1=accent, a2=secondary, seal, glow,
-- paper, paper-shade, rod1, rod2); painel vem do livro aprovado na 0.19.0 (.cfg[data-theme]).
-- Quel'Thalas não tem painel nesse livro: derivado das cores do próprio mockup.
local definitions = {
    quelthalas = { tone = "dark", accent = "e0a33f", secondary = "e8c46a", glow = "ffd38a", seal = "9e2a35",
        paper = "ecd9b0", paperShade = "c9a46e", rod = "6a2228", rodDark = "24080c",
        panel = "5a1420", panel2 = "24080c", frameLight = "e8c46a", frame = "7a5a2a", frameDark = "1e0a06",
        ink = "fff2dc", inkSoft = "f0d0b0", inkDim = "c09a7a", highlight = "e8c46a", panelGlow = "ffd38a",
        sap = "ff6a4a", onHighlight = "2a0f04",
        crest = 255126, roundCrest = true, provisional = true },
    alliance = { tone = "dark", accent = "7fb0f0", secondary = "e0bc5a", glow = "ffe3a3", seal = "1e4496",
        paper = "ece2c6", paperShade = "c8b48a", rod = "2a56b0", rodDark = "0c1c48",
        panel = "1e4496", panel2 = "102a62", frameLight = "f0d07a", frame = "9a7a30", frameDark = "2a1e06",
        ink = "f4f6fc", inkSoft = "cdd8f0", inkDim = "93a6cf", highlight = "f0c850", panelGlow = "8ac4ff",
        sap = "f0c850", onHighlight = "1a1004",
        crest = 516949 },
    horde = { tone = "dark", accent = "ff5a3a", secondary = "c9a15a", glow = "ffb36b", seal = "8c1414",
        paper = "e6d0b0", paperShade = "b88a60", rod = "3a3634", rodDark = "0a0606",
        panel = "7a1212", panel2 = "1a0606", frameLight = "8a8480", frame = "4a4644", frameDark = "161414",
        ink = "f8ece0", inkSoft = "f0c8b4", inkDim = "c48e7c", highlight = "f0b23a", panelGlow = "ff5a2a",
        sap = "f0b23a", onHighlight = "2a0f04",
        crest = 516953 },
    neutral = { tone = "light", accent = "4fd0a8", secondary = "c8a24a", glow = "eadcff", seal = "2f6a58",
        paper = "ecdcb8", paperShade = "c9ae7e", rod = "7a5a2a", rodDark = "2a1a08",
        panel = "efe2c2", panel2 = "dcc79c", frameLight = "7a5434", frame = "3a2216", frameDark = "1e110b",
        ink = "2a1d12", inkSoft = "6a5440", inkDim = "8a7660", highlight = "2f8a6e", panelGlow = "d7b45a",
        sap = "a8781f", onHighlight = "ffffff",
        crest = 616345, roundCrest = true },
    druid = { tone = "dark", accent = "5ee6a8", secondary = "c9a8ff", glow = "e6dcff", seal = "2a6a4a",
        paper = "e6e0c4", paperShade = "b0ac80", rod = "5a3c24", rodDark = "1e120a",
        panel = "1d4a36", panel2 = "0e2a20", frameLight = "a07a4a", frame = "6a4a2c", frameDark = "24140a",
        ink = "eef6ec", inkSoft = "bfe0cc", inkDim = "86b39a", highlight = "c9a8ff", panelGlow = "5ee6a8",
        sap = "ff9a3a", onHighlight = "1a1030",
        crest = 1389453, crestCoords = { 0, .90625, 0, .90625 } },
    hunter = { tone = "dark", accent = "aad372", secondary = "8aa4c8", glow = "dceaff", seal = "4f7a22",
        paper = "eadab8", paperShade = "c4a478", rod = "8a4a1c", rodDark = "2a1206",
        panel = "6e3a16", panel2 = "3e1e0a", frameLight = "8aa4c8", frame = "3a4a66", frameDark = "0e1420",
        ink = "fff4e4", inkSoft = "f2d4b0", inkDim = "c89a70", highlight = "aad372", panelGlow = "9cc8ff",
        sap = "ff8040", onHighlight = "1a2410",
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
-- Tons derivados do papel e do selo, iguais em proporção em todos os temas.
local function derive(result)
    result.paperFooter = Themes.Mix(result.paper, result.paperShade, .3)
    result.paperBox = Themes.Mix(result.paper, "ffffff", .25)
    result.paperDisabled = Themes.Mix(result.paperShade, result.paperInkMuted, .3)
    result.sealDark = Themes.Mix(result.seal, "000000", .55)
    result.sealRim = Themes.Mix(result.secondary, "ffffff", .35)
    result.rodLight = Themes.Mix(result.rod, "ffffff", .45)
    -- Aro da capa: a2 a 55% (cor e alfa separados), preto a 35% e o fio de a2 a 25%, salvo o que o tema define.
    result.coverRim = result.coverRim or result.secondary
    result.coverRimAlpha = result.coverRimAlpha or .55
    result.coverInset = result.coverInset or .35
    return result
end
-- Lista os brasões declarados por tema para a verificação de recursos do cliente.
function Themes.Crests()
    local result = {}
    for _, key in ipairs(Themes.ORDER) do
        result[#result + 1] = { key = key, crest = definitions[key].crest }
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
    local result = { key = key, name = Themes.NAMES[key] }
    for field, value in pairs(shared) do result[field] = value end
    for field, value in pairs(books[key]) do result[field] = value end
    for field, value in pairs(definitions[key]) do
        if type(value) == "table" then
            local list = {}; for index, item in ipairs(value) do list[index] = item end
            result[field] = list
        else result[field] = value end
    end
    return derive(result)
end
