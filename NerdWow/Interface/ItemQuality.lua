local _, addon = ...
-- Cores de qualidade de item num só lugar (Enum.ItemQuality: 0 Pobre a 8 Token de herança).
-- Duas tintas: `Color` é a cor do jogo, para fundo escuro (bordas de ícone, recompensas da missão);
-- `Paper` é a mesma família escurecida para ler sobre o pergaminho claro (lista do vendedor).
local ItemQuality = {}
addon.ItemQuality = ItemQuality

local BRIGHT = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80", "00ccff", "00ccff" }
local PAPER = { [0] = "6b6b6b", "2a1d12", "1d6e12", "0b4f9e", "6b2a9e", "a65300", "8a6d2b", "0a6f92", "0a6f92" }

local function index(quality)
    if type(quality) ~= "number" or quality ~= quality then return nil end
    return quality
end

-- Qualidade ausente ou desconhecida: `fallback` (padrão: branco, a cor de Comum).
function ItemQuality.Color(quality, fallback)
    return BRIGHT[index(quality)] or fallback or BRIGHT[1]
end

-- Qualidade ausente ou desconhecida: `fallback` (sem padrão; quem chama escolhe a tinta do papel).
function ItemQuality.Paper(quality, fallback)
    return PAPER[index(quality)] or fallback
end
