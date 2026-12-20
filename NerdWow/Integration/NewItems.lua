local _,addon=...
-- Itens novos já vistos do personagem atual (0.56.4; Dev/Bolsa-e-Comércio.md, "Itens novos"). A bolsa do NerdWow
-- (Integration/BagButtons.lua) pergunta aqui se um item que o jogo marca como novo já foi visto, e avisa quando o
-- jogador vê um item. O conjunto mora no inventário da conta (campo newSeen do personagem, Inventory/Account.lua),
-- pela base real (AccountInventoryAPI.RealStore): os dados fictícios do autoteste nunca entram nele.
-- Poda: a cada leitura completa das bolsas (Prune), só ficam as chaves de itens que ainda estão nelas. Item que sai e
-- volta (vendido e recomprado, enviado e recebido) tem GUID novo e brilha de novo.
local M={}
addon.NewItemsAPI=M
local N=addon.NewItemsSeen
local st={store=nil,guid=nil,set=nil,count=0,warned=false,pruned=0}

local function store() local inv=addon.AccountInventoryAPI; return inv and inv.RealStore and inv.RealStore() end
local function owner() local inv=addon.AccountInventoryAPI; local me=inv and inv.Me and inv.Me(); return me and me.guid end
-- Conjunto do personagem atual; relido quando o personagem ou a base mudam. nil: sem base ou sem personagem.
local function load()
    local base,guid=store(),owner()
    if not base or not guid then return nil end
    if st.store~=base or st.guid~=guid or not st.set then
        st.store,st.guid=base,guid
        st.set,st.count=N.Decode(base.NewSeen(guid))
    end
    return st.set
end
-- Gravação que falha (base só leitura, personagem ainda sem registro) fica no diagnóstico, uma vez por sessão.
local function save()
    local text=N.Encode(st.set)
    local ok=st.store.SetNewSeen(st.guid,text)
    if not ok and not st.warned then
        st.warned=true
        addon.DiagnosticAPI.Record("interface","new_items_save_failed",{message="itens vistos não gravados"},{stage="new_items"})
    end
    return ok
end

function M.Has(key)
    local set=load()
    return set~=nil and key~=nil and set[key]==true
end
-- Lembra uma chave. false: chave inválida, já lembrada, sem base ou conjunto cheio mesmo depois da poda.
function M.Add(key)
    if not N.Valid(key) then return false end
    local set=load()
    if not set or set[key] then return false end
    if st.count>=N.MAX_KEYS then M.Prune() end
    if st.count>=N.MAX_KEYS then
        if not st.warned then
            st.warned=true
            addon.DiagnosticAPI.Record("interface","new_items_full",{message="conjunto de itens vistos cheio"},{stage="new_items"})
        end
        return false
    end
    set[key]=true; st.count=st.count+1
    save()
    return true
end
-- Poda pelas chaves das bolsas de agora (BagAPI.ItemKeys). Leitura incompleta (item ainda sem GUID) não poda.
-- Devolve quantas chaves saíram.
function M.Prune()
    local set=load()
    local api=addon.BagAPI
    if not set or st.count==0 or not api or not api.ItemKeys then return 0 end
    local present,complete=api.ItemKeys()
    if not present or not complete then return 0 end
    local removed=N.Prune(set,present)
    if removed>0 then st.count=st.count-removed; st.pruned=st.pruned+removed; save() end
    return removed
end
function M.Count() load(); return st.count or 0 end
-- Bytes de todos os conjuntos da conta no SavedVariables (leitor do autoteste).
function M.Bytes() local base=store(); return base and base.NewSeenBytes() or 0 end

-- /nerdwow novos: por bolsa, casas que o jogo marca como novas, quantas o NerdWow já viu e quantas brilham agora.
local NAMES={[0]="Mochila"}
function M.Report()
    local api,buttons=addon.BagAPI,addon.BagButtons
    if not api or not api.Available() or not buttons then return nil end
    local ids=api.BagIDs()
    local reagent=ids[#ids]
    local rows=buttons.NewItemsReport(ids)
    for _,row in ipairs(rows) do
        row.name=NAMES[row.bag] or (row.bag==reagent and "Bolsa de reagentes") or ("Bolsa "..row.bag)
    end
    local window,bags=addon.BagWindow,addon.BagsWindowUI
    return {bags=rows,enabled=window~=nil and window.Enabled~=nil and window.Enabled(),
        open=bags~=nil and bags.IsShown() and bags.Tab()=="bags",remembered=M.Count(),bytes=M.Bytes(),pruned=st.pruned,
        stored=load()~=nil}
end

-- Entrada no mundo: poda depois que as bolsas carregam (leitura incompleta espera a próxima). Sem a API de contêineres
-- (cliente simulado ou restrito) não há bolsas a podar: nenhum receptor é criado, como no inventário da conta.
if rawget(_G,"CreateFrame") and rawget(_G,"C_Container") then
    local events=CreateFrame("Frame")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:SetScript("OnEvent",function()
        local timer=rawget(_G,"C_Timer")
        if timer and timer.After then timer.After(3,function()
            local ok,fault=addon.DiagnosticAPI.Try(M.Prune)
            if not ok then addon.DiagnosticAPI.Record("interface","new_items_prune_failed",fault,{stage="new_items"}) end
        end) end
    end)
end
