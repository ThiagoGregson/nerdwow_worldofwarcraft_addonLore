local _,addon=...
local J,M={},addon.Mounts
addon.JournalLoot=J
local store
local expansions={"classic","tbc","wotlk","cata","mop","wod","legion","bfa","sl","df","tww","midnight"}
local difficulties={1,2,23,8,24,7,3,5,4,6,250,17,14,15,16,33,9,220,233,242,243}
J.quests={
    [46017]={frag=45038,need=30,name="Fragmentos de Val'anyr",place="Ulduar",exp="wotlk",quest=true,
        classes={DRUID=true,PALADIN=true,PRIEST=true,SHAMAN=true}},
    [49623]={frag=50274,need=50,name="O trono fragmentado",place="Cidadela da Coroa de Gelo · 25",exp="wotlk",quest=true,
        classes={DEATHKNIGHT=true,PALADIN=true,WARRIOR=true}},
}

J.questKeys={}
for id in pairs(J.quests) do J.questKeys[#J.questKeys+1]=tostring(id) end

-- A chave preserva os bônus que distinguem visuais de dificuldades diferentes.
local function add(cache,item,d)
    local id=item.itemID
    local mount=C_MountJournal.GetMountFromItem(id)
    local key=addon.AccountInventory.ItemString(item.link) or tostring(id)
    local routes
    if mount and mount>0 then
        routes=cache.mounts[mount] or {}
        cache.mounts[mount]=routes
    else
        local _,_,_,_,_,class=C_Item.GetItemInfoInstant(id)
        if class~=2 and class~=4 then return end
        routes=cache.items[key]
        if not routes then
            routes={}
            cache.items[key]=routes
            cache.keys[#cache.keys+1]=key
        end
    end
    routes[#routes+1]=d
    cache.byItem[id]=cache.byItem[id] or {}
    cache.byItem[id][mount and mount>0 and mount or key]=true
end

-- Iteração retomável. A seleção do Diário é refeita ao voltar de cada pausa.
local function scan(cache)
    local tier,instance,difficulty
    local start
    local function selectPage()
        EJ_SelectTier(tier)
        if instance then EJ_SelectInstance(instance) end
        if difficulty then EJ_SetDifficulty(difficulty) end
    end
    local function budget()
        if debugprofilestop()-start>=3 then
            coroutine.yield()
            start=debugprofilestop()
            selectPage()
        end
    end
    start=debugprofilestop()
    for t=1,EJ_GetNumTiers() do
        tier,instance,difficulty=t,nil,nil
        EJ_SelectTier(tier)
        for _,raid in ipairs({false,true}) do
            local n=1
            while true do
                local jid,place,_,_,_,_,_,_,_,_,map=EJ_GetInstanceByIndex(n,raid)
                if not jid or jid<=0 then break end
                instance,difficulty=jid,nil
                EJ_SelectInstance(instance)
                local bosses={}
                local index=1
                while true do
                    local name,_,encounter,_,_,_,boss,zone=EJ_GetEncounterInfoByIndex(index,instance)
                    if not encounter or encounter<=0 then break end
                    bosses[encounter]={name=name,boss=boss or encounter,map=zone or map,index=index}
                    index=index+1
                    budget()
                end
                for _,diff in ipairs(difficulties) do
                    if EJ_IsValidInstanceDifficulty(diff) and (diff<64 or C_EncounterJournal.InstanceHasDifficultyID(diff)) then
                        difficulty=diff
                        EJ_SetDifficulty(diff)
                        for i=1,EJ_GetNumLoot() do
                            for k=1,EJ_GetNumEncountersForLootByIndex(i) do
                                local item=C_EncounterJournal.GetLootInfoByIndex(i,k)
                                local attempts=0
                                while not (item and item.itemID and item.link) and attempts<8 do
                                    coroutine.yield()
                                    start=debugprofilestop()
                                    selectPage()
                                    item=C_EncounterJournal.GetLootInfoByIndex(i,k)
                                    attempts=attempts+1
                                end
                                local b=item and bosses[item.encounterID]
                                if not item or not item.itemID or not item.link then cache.incomplete=true
                                elseif b then
                                    add(cache,item,{tier=t,instance=instance,encounter=item.encounterID,boss=b.boss,
                                        map=b.map,index=b.index,name=b.name,place=place,difficulty=diff,exp=expansions[t]})
                                end
                                budget()
                            end
                            budget()
                        end
                    end
                    budget()
                end
                n=n+1
                budget()
            end
        end
    end
end

function J.Start(db)
    if db.ReadOnly() or not rawget(_G,"EJ_GetNumTiers") or not rawget(_G,"C_EncounterJournal") then return end
    store=db
    local root=db.Root()
    local _,build=GetBuildInfo()
    local old=root.journalLoot
    if type(old)=="table" and type(old.keys)=="table" and type(old.mounts)=="table" and type(old.items)=="table" and old.build==build and not old.incomplete then M.drops=old.mounts; J.ready=old; return end
    local cache={build=build,keys={},items={},byItem={},mounts={}}
    J.scanning=true
    local job=coroutine.create(scan)
    local function step()
        if InCombatLockdown() or (EncounterJournal and EncounterJournal:IsShown()) or EJ_GetNumTiers()==0 then
            C_Timer.After(1,step); return
        end
        local tier,diff=EJ_GetCurrentTier(),EJ_GetDifficulty()
        local class,spec=EJ_GetLootFilter()
        local slot=C_EncounterJournal.GetSlotFilter()
        EJ_SetLootFilter(0,0)
        C_EncounterJournal.ResetSlotFilter()
        local ok,err=coroutine.resume(job,cache)
        if tier and tier>0 then EJ_SelectTier(tier) end
        if diff and diff>0 then EJ_SetDifficulty(diff) end
        EJ_SetLootFilter(class,spec)
        C_EncounterJournal.SetSlotFilter(slot)
        if not ok then
            J.scanning=false
            addon.DiagnosticAPI.Record("interface","journal_scan_failed",err,{stage="loot"})
        elseif coroutine.status(job)=="dead" then
            J.scanning=false
            if not next(cache.byItem) then cache.incomplete=true end
            J.ready=cache
            root.journalLoot=cache
            M.drops=cache.mounts
            addon.CollectionsUI.Reload()
        else C_Timer.After(0,step) end
    end
    C_Timer.After(2,step)
end

function J.Open(m)
    local d=m.drop
    if InCombatLockdown() or not d.encounter then return end
    if EncounterJournal_LoadUI() then
        EncounterJournal_OpenJournal(d.difficulty,d.instance,d.encounter,nil,nil,m.item,d.tier)
    end
end

function J.List()
    local cache=store and store.Root().journalLoot
    if not cache or cache~=J.ready then return {},{} end
    return cache.keys,cache.items
end

function J.Fragments(pause)
    local counts={}
    for _,q in pairs(J.quests) do counts[q.frag]=0 end
    if store then
        store.Each(function(h)
            local id=addon.AccountInventory.ItemID(h.item)
            if h.kind~="guild" and counts[id] then counts[id]=counts[id]+h.count end
        end,pause)
    end
    return counts
end

-- Restrições explícitas do item. A proficiência de equipamento não limita
-- por si só a aprendizagem de aparências pela conta.
local function allowed(item)
    local api=rawget(_G,"C_TooltipInfo")
    local format=rawget(_G,"ITEM_CLASSES_ALLOWED")
    if not api or not api.GetHyperlink or not format then return end
    local prefix=format:match("^(.-)%%")
    if not prefix or prefix=="" then return end
    local tooltip=api.GetHyperlink(addon.AccountInventory.Link(item))
    for _,line in ipairs(tooltip and tooltip.lines or {}) do
        local text=line.leftText
        if text and text:find(prefix,1,true)==1 then
            local set={}
            local names=text:sub(#prefix+1):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
            for part in names:gmatch("[^,]+") do
                local label=part:match("^%s*(.-)%s*$")
                for class,name in pairs(LOCALIZED_CLASS_NAMES_MALE) do
                    if label==name or label==(LOCALIZED_CLASS_NAMES_FEMALE or {})[class] then set[class]=true end
                end
            end
            if next(set) then return set end
        end
    end
end

function J.Read(key,routes,counts)
    local id=addon.AccountInventory.ItemID(key)
    local quest=J.quests[id]
    local info=addon.AccountInventoryAPI.Info(key)
    if info.appearance~="tenho" and info.appearance~="faltando" then return end
    local d=quest or routes[1]
    local kind=info.classID==2 and "arma" or "armadura"
    local details=d.name.." · "..d.place
    if d.difficulty and GetDifficultyInfo then details=details.." · "..(GetDifficultyInfo(d.difficulty) or d.difficulty) end
    if quest then details=counts[d.frag].."/"..d.need.." fragmentos · "..details end
    return {id="t:"..key,item=id,link=addon.AccountInventory.Link(key),key=addon.ItemSearch.Fold(info.name),
        name=info.name,icon=info.icon,owned=info.appearance=="tenho",kind=kind,classes=d.classes or allowed(key),
        source=quest and "missão" or "chefe",sourceText=details,drop=d,routes=routes}
end
