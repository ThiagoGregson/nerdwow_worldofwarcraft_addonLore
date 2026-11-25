local _, addon = ...
-- Brasões de reserva em ordem, quando o do tema não existe no cliente: 132487 é
-- Interface\Icons\INV_BannerPVP_03 (estandarte neutro); 134400 é INV_Misc_QuestionMark.
local Themes = { CREST_RESERVES = { 132487, 134400 } }
addon.DialogueThemes = Themes
local maps = { [94]=true, [95]=true, [110]=true, [122]=true, [2393]=true, [2395]=true,
    [2424]=true, [2432]=true, [2443]=true, [2537]=true, [2565]=true, [2566]=true, [2594]=true, [2605]=true }
local definitions = {
    quelthalas = { accent="e0a33f", secondary="b8323f", glow="ffd38a",
        crest="Interface\\Icons\\INV_Misc_Tournaments_banner_BloodElf", roundCrest=true },
    alliance = { accent="4f86d1", secondary="d7b45a", glow="ffe3a3",
        crest="Interface\\FriendsFrame\\PlusManz-Alliance" },
    horde = { accent="c4472c", secondary="c9a15a", glow="ffb36b",
        crest="Interface\\FriendsFrame\\PlusManz-Horde" },
    neutral = { accent="7fa58c", secondary="c2a56a", glow="d9f0dc",
        crest=132487, roundCrest=true },
}
-- Lista os brasões declarados por tema para a verificação de recursos do cliente.
function Themes.Crests()
    local result = {}
    for _, key in ipairs({ "quelthalas", "alliance", "horde", "neutral" }) do
        result[#result + 1] = { key = key, crest = definitions[key].crest }
    end
    return result
end
function Themes.Resolve(location, npc, fixed)
    local key = "neutral"
    if definitions[fixed] then key=fixed
    elseif location and maps[location.mapID] then key = "quelthalas"
    elseif npc and npc.faction == "Alliance" then key = "alliance"
    elseif npc and npc.faction == "Horde" then key = "horde" end
    local result = { key=key, night="07060a", subtitle="f3e9d2", option="d8ccb4", muted="a99d86" }
    for field, value in pairs(definitions[key]) do result[field] = value end
    return result
end
