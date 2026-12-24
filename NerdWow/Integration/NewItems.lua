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

-- Linha do tempo da última entrada no mundo (0.57.1; Dev/Bolsa-e-Comércio.md, "Brilho preso ao entrar no mundo").
-- Cinco momentos, cada um gravado só na primeira vez depois do PLAYER_ENTERING_WORLD: entrada, primeiro
-- BAG_UPDATE_DELAYED, primeira pintura da bolsa, 3 s depois e primeira abertura. Cada momento conta as casas que o jogo
-- marca como novas, as casas com item e quantas têm GUID, as casas esperando GUID e as casas com brilho visível nos
-- botões (e quantas sem a regra autorizar). Gravada na raiz do autoteste (NerdWow_SelfTest.newItemsTimeline, campo
-- aditivo) para o leitor mostrar; nada do personagem além de contagens.
M.STAGES={"entrada","bag_update","pintura","3s","abertura"}
local STAGE={}
for index,name in ipairs(M.STAGES) do STAGE[name]=index end
local function clock() local f=rawget(_G,"GetTime"); return f and f() or 0 end
local function size(bag)
    local C=rawget(_G,"C_Container")
    local n=C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag)
    return type(n)=="number" and math.min(n,addon.Bag.MAX_SLOTS) or 0
end
local function snapshot()
    local api,buttons=addon.BagAPI,addon.BagButtons
    local s={game=0,items=0,guid=0,wait=0,lit=0,unauth=0}
    if not api or not api.Available() then return s end
    for _,bag in ipairs(api.BagIDs()) do
        for slot=1,size(bag) do
            local key,isGuid=api.ItemKey(bag,slot)
            if key then s.items=s.items+1; if isGuid then s.guid=s.guid+1 end end
            if api.IsNewItem(bag,slot) then s.game=s.game+1 end
        end
    end
    if buttons then
        local audit=buttons.GlowAudit()
        s.lit,s.unauth,s.wait=audit.lit,audit.unauthorized,buttons.Waiting()
    end
    return s
end
-- writer(timeline) grava a linha do tempo (SelfTest handle: SetNewItemsTimeline); nil desliga a gravação.
function M.UseTimelineStore(writer) st.saveTimeline=writer end
-- kind: "login", "reload" ou "zona" (PLAYER_ENTERING_WORLD com isInitialLogin, isReloadingUi ou nenhum dos dois).
function M.BeginTimeline(kind)
    local version=addon.Wow and addon.Wow.Version and addon.Wow.Version() or nil
    local now=rawget(_G,"time")
    st.timeline={kind=kind,at=now and now() or nil,version=version,stages={}}
    st.started,st.marked=clock(),{}
end
-- Grava um momento (uma vez por entrada no mundo). Durante o autoteste (fonte ou memória fictícias) nada é gravado.
function M.Mark(stage)
    local line=st.timeline
    if not line or not STAGE[stage] or st.marked[stage] then return false end
    if addon.BagButtons and addon.BagButtons.Faked and addon.BagButtons.Faked() then return false end
    st.marked[stage]=true
    local s=snapshot()
    s.s=stage; s.t=math.max(0,math.floor((clock()-st.started)*1000+.5))
    line.stages[#line.stages+1]=s
    if st.saveTimeline then st.saveTimeline(line) end
    return true
end
function M.Timeline() return st.timeline end
-- Marca do jogo que mudou ou bolsa que atualizou: só as casas cuja decisão mudou são repintadas (BagButtons.Recheck).
function M.Changed()
    local buttons=addon.BagButtons
    return buttons and buttons.Recheck and buttons.Recheck() or 0
end

-- /nerdwow novos: por bolsa, pela regra e pelo que os botões mostram (BagButtons.NewItemsReport), e a linha do tempo.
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
        stored=load()~=nil,timeline=st.timeline}
end

-- Entrada no mundo: linha do tempo, reconferência do brilho e poda depois que as bolsas carregam (leitura incompleta
-- espera a próxima). Sem a API de contêineres (cliente simulado ou restrito) não há bolsas: nenhum receptor é criado,
-- como no inventário da conta. Falhas viram diagnóstico (DiagnosticAPI.Try), nunca são caladas.
local function guarded(code,fn,...)
    local ok,fault=addon.DiagnosticAPI.Try(fn,...)
    if not ok then addon.DiagnosticAPI.Record("interface",code,fault,{stage="new_items"}) end
end
function M.OnEvent(name,isLogin,isReload)
    if name=="PLAYER_ENTERING_WORLD" then
        M.BeginTimeline(isLogin and "login" or isReload and "reload" or "zona")
        guarded("new_items_timeline_failed",M.Mark,"entrada")
        local timer=rawget(_G,"C_Timer")
        if timer and timer.After then addon.Performance.Timer("NewItems.After",timer.After,3,function()
            guarded("new_items_recheck_failed",M.Changed)
            guarded("new_items_timeline_failed",M.Mark,"3s")
            guarded("new_items_prune_failed",M.Prune)
        end) end
        return
    end
    guarded("new_items_recheck_failed",M.Changed)
    if name=="BAG_UPDATE_DELAYED" then guarded("new_items_timeline_failed",M.Mark,"bag_update") end
end
if rawget(_G,"CreateFrame") and rawget(_G,"C_Container") then
    local events=CreateFrame("Frame")
    for _,name in ipairs({"PLAYER_ENTERING_WORLD","BAG_UPDATE_DELAYED","BAG_NEW_ITEMS_UPDATED"}) do events:RegisterEvent(name) end
    events:SetScript("OnEvent",addon.Performance.Wrap("NewItems.OnEvent",function(_,name,a,b) M.OnEvent(name,a,b) end))
end
