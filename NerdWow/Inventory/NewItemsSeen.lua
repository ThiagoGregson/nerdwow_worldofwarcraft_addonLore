local _,addon=...
-- Itens novos já vistos (0.56.4; Dev/Bolsa-e-Comércio.md, "Itens novos"). Lua puro: o conjunto de chaves dos itens que
-- o jogador já viu na bolsa do NerdWow, por personagem. A chave é o GUID do item sem o prefixo "Item-" (BagAPI.ItemKey)
-- ou a reserva "L" .. itemString .. "@bolsa:casa". Guardado como texto compacto "chave;chave;..." no inventário da
-- conta (Inventory/Account.lua, campo newSeen do personagem), em ordem, para a gravação não mudar sem mudança real.
local N={MAX_KEYS=256,MAX_KEY=96,SEPARATOR=";"}
addon.NewItemsSeen=N
-- Chave aceita: texto de 1 a MAX_KEY bytes, sem o separador e sem espaços.
function N.Valid(key)
    return type(key)=="string" and key~="" and #key<=N.MAX_KEY and not key:find("[;%s]")
end
-- Texto salvo -> conjunto e quantidade. Chave inválida ou acima do limite sai.
function N.Decode(text)
    local set,count={},0
    if type(text)~="string" then return set,0 end
    for key in text:gmatch("[^;]+") do
        if count<N.MAX_KEYS and N.Valid(key) and not set[key] then set[key]=true; count=count+1 end
    end
    return set,count
end
-- Conjunto -> texto salvo, em ordem.
function N.Encode(set)
    local list={}
    for key in pairs(set or {}) do if N.Valid(key) then list[#list+1]=key end end
    table.sort(list)
    return table.concat(list,N.SEPARATOR),#list
end
function N.Count(set) local n=0; for _ in pairs(set or {}) do n=n+1 end; return n end
-- Poda: só ficam as chaves de itens que ainda estão nas bolsas (present = conjunto de chaves). Devolve quantas saíram.
function N.Prune(set,present)
    local removed=0
    for key in pairs(set) do if not present[key] then set[key]=nil; removed=removed+1 end end
    return removed
end
