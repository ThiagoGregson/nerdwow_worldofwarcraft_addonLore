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

-- Inteiros em base 32 com bit de continuação. O alfabeto não exige escapes em Lua.
local alphabet="0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-"
local digits={}
for i=1,#alphabet do digits[alphabet:byte(i)]=i-1 end
local function pack(n)
    local i=n%32+1
    if n<32 then return alphabet:sub(i,i) end
    return alphabet:sub(i+32,i+32)..pack(math.floor(n/32))
end
local function unpackNumber(s,p)
    local value,mul=0,1
    repeat
        local d=assert(digits[s:byte(p)],"journal_digit")
        p=p+1
        value=value+(d%32)*mul
        if d<32 then return value,p end
        mul=mul*32
    until mul>2^45
    error("journal_range")
end

-- Uma rota por encontro e variante. A ordem de difficulties faz parte do formato.
local function decode(s,visit)
    local p=1
    while p<=#s do
        local enc,instance,variant,mask
        enc,p=unpackNumber(s,p)
        instance,p=unpackNumber(s,p)
        variant,p=unpackNumber(s,p)
        mask,p=unpackNumber(s,p)
        visit(enc,instance,variant,mask)
    end
end
local function entryBytes(id,value)
    return #tostring(id)+#value+10 -- [id] = "valor", CRLF
end
function J.Put(db,id,enc,instance,variant,mask)
    local old=db.items[id]
    local updated,hit="",false
    local function append(e,i,v,m)
        if enc==e and instance==i and variant==v then
            m=bit.bor(m,mask)
            hit=true
        end
        updated=updated..pack(e)..pack(i)..pack(v)..pack(m)
    end
    if old then decode(old,append) end
    if not hit then append(enc,instance,variant,mask) end
    db.items[id]=updated
    db.bytes=db.bytes+entryBytes(id,updated)-(old and entryBytes(id,old) or 0)
end

local current,keys,items,names,places
local function indexRoute(id,enc,instance,v,mask)
    local meta=current.bosses[enc]
    local tier,p=unpackNumber(meta,1)
    local index,boss,map
    index,p=unpackNumber(meta,p)
    boss,p=unpackNumber(meta,p)
    map=unpackNumber(meta,p)
    local source=math.floor(v/2)
    local routes
    if v%2==1 then
        routes=M.drops[source]
        if not routes then
            routes={}; M.drops[source]=routes
            J.progress.mounts=J.progress.mounts+1
        end
    else
        local key=id..":"..source
        routes=items[key]
        if not routes then
            routes={source=source}
            items[key]=routes
            keys[#keys+1]=key
            J.progress.appearances=#keys
        end
    end
    -- Uma queda de sessão durante a publicação pode repetir a última página.
    for _,existing in ipairs(routes) do
        if existing.encounter==enc and existing.instance==instance then
            local bit=existing.bit
            if math.floor(mask/bit)%2==1 then mask=mask-bit end
        end
    end
    local flag=1
    for k,diff in ipairs(difficulties) do
        if mask<flag then break end
        if mask%(flag*2)>=flag then
            routes[#routes+1]={encounter=enc,instance=instance,difficulty=diff,bit=flag,tier=tier,
                exp=expansions[tier],index=index,boss=boss,map=map}
        end
        flag=flag*2
    end
end

function J.Describe(d)
    if not d or not d.encounter or d.name then return end
    names[d.encounter]=names[d.encounter] or EJ_GetEncounterInfo(d.encounter)
    places[d.instance]=places[d.instance] or EJ_GetInstanceInfo(d.instance)
    d.name=names[d.encounter] or ("Chefe "..d.encounter)
    d.place=places[d.instance] or ("Instância "..d.instance)
end

function J.Migrate(root,bytes)
    local old=root.journalLoot
    if type(old)~="table" or old.format~=2 then
        root.journalLoot=nil
        if old then
            addon.DiagnosticAPI.Record("interface","journal_migrated",
                {message=bytes and ("Removidos "..bytes.." bytes") or "Mapa legado descartado. Tamanho em disco indisponível no cliente."},
                {stage="loot"})
        end
        return true
    end
end

local function identify(item)
    if not item or not item.itemID then return end
    local mount=C_MountJournal.GetMountFromItem(item.itemID)
    if mount and mount>0 then return mount*2+1 end
    local _,_,_,_,_,class=C_Item.GetItemInfoInstant(item.itemID)
    if class~=2 and class~=4 then return false end
    if not item.link then return end
    local appearance,source=C_TransmogCollection.GetItemInfo(item.link)
    if appearance and appearance>0 and source and source>0 then return source*2 end
    return false
end

local function clock() return debugprofilestop() end
local deadline
local selection,watching
local function watchSelection()
    if not watching and hooksecurefunc then
        hooksecurefunc("EJ_SelectInstance",function() selection=nil end)
        watching=true
    end
end
local function budget()
    if clock()>=deadline then coroutine.yield() end
end

-- A unidade de retomada é uma instância. Só publicamos rotas de uma página lida.
local function instanceJob(page)
    local bosses,found={},{}
    for index=1,200 do
        local name,_,enc,_,_,_,boss,map=EJ_GetEncounterInfoByIndex(index,page.id)
        if not enc or enc<=0 then break end
        bosses[enc]=pack(page.tier)..pack(index)..pack(boss or enc)..pack(map or page.map or 0)
        budget()
    end
    if not next(bosses) then page.failed=true; return end
    local answered=false
    for pos,diff in ipairs(difficulties) do
        if EJ_IsValidInstanceDifficulty(diff) and (diff<64 or C_EncounterJournal.InstanceHasDifficultyID(diff)) then
            page.diff=diff
            if EJ_GetDifficulty()~=diff then EJ_SetDifficulty(diff) end
            budget()
            local count=EJ_GetNumLoot()
            budget()
            if count and count>0 then answered=true elseif not count then page.failed=true end
            for i=1,count or 0 do
                local n=EJ_GetNumEncountersForLootByIndex(i)
                for k=1,math.max(1,n or 0) do
                    local item=C_EncounterJournal.GetLootInfoByIndex(i,k)
                    local v=identify(item)
                    if v==nil and not page.waited then
                        page.waited=true
                        coroutine.yield()
                        item=C_EncounterJournal.GetLootInfoByIndex(i,k)
                        v=identify(item)
                    end
                    if v==nil then page.failed=true
                    elseif v and bosses[item.encounterID] then
                        local enc=item.encounterID
                        local id=item.itemID
                        local key=id..":"..enc..":"..v
                        local row=found[key] or {id=id,enc=enc,v=v,mask=0}
                        local bit=2^(pos-1)
                        if math.floor(row.mask/bit)%2==0 then row.mask=row.mask+bit end
                        found[key]=row
                    end
                    budget()
                end
            end
        end
        budget()
    end
    if not answered then page.failed=true end
    page.publishing=true
    coroutine.yield()
    for _,row in pairs(found) do
        local enc=row.enc
        if not current.bosses[enc] then
            current.bosses[enc]=bosses[enc]
            current.bytes=current.bytes+entryBytes(enc,bosses[enc])
        end
        local mask=row.mask
        J.Put(current,row.id,enc,page.id,row.v,mask)
        indexRoute(row.id,enc,page.id,row.v,mask)
        budget()
    end
end

local function restore()
    for id,s in pairs(current.items) do
        decode(s,function(...)
            indexRoute(id,...)
            budget()
        end)
    end
end

local function discover(queue)
    local seen={}
    for t=1,EJ_GetNumTiers() do
        for _,raid in ipairs({false,true}) do
            for n=1,300 do
                if EJ_GetCurrentTier()~=t then EJ_SelectTier(t) end
                local id,name,_,_,_,_,_,_,_,_,map=EJ_GetInstanceByIndex(n,raid)
                if not id or id<=0 then budget(); break end
                if not seen[id] then
                    queue[#queue+1]={id=id,name=name,tier=t,map=map}
                    seen[id]=true
                end
                budget()
            end
        end
    end
end

-- Mesmo delimitador e CRLF usados pelo arquivo do cliente. Não varre o mapa.
function J.Size(db)
    local total=db.bytes+#('["journalLoot"] = {\r\n},\r\n')
    for _,key in ipairs({"build","format","cursor","failed","bytes","items","bosses","done"}) do
        local v=db[key]
        if v~=nil then
            local repr=type(v)=="table" and "{\r\n}" or type(v)=="string" and ('"'..v..'"') or tostring(v)
            total=total+#('["'..key..'"] = '..repr..',\r\n')
        end
    end
    return total
end

function J.Status()
    local p=J.progress or {}
    return {bytes=current and J.Size(current) or 0,done=p.done==true,failed=current and current.failed or 0,
        mounts=p.mounts or 0,appearances=p.appearances or 0}
end

function J.Start(db)
    if db.ReadOnly() then return end
    store=db
    local root=db.Root()
    J.Migrate(root)
    if not rawget(_G,"EJ_GetNumTiers") or not rawget(_G,"C_EncounterJournal") then return end
    local _,build=GetBuildInfo()
    if current and current==root.journalLoot and current.build==build then return end
    local old=root.journalLoot
    if not old or old.build~=build then
        root.journalLoot={format=2,build=build,items={},bosses={},cursor=0,failed=0,bytes=0}
    end
    current=root.journalLoot
    local dbmap=current
    keys,items,names,places,M.drops={},{},{},{},{}
    local p={mounts=0,appearances=0,number=0,total=0,percent=0,elapsed=0}
    J.progress,J.scanning=p,true
    local queue,phase,job,page={}, "restore",coroutine.create(restore)
    local retries,initial=0,current.cursor
    local function finish()
        selection=nil
        local notify=not current.done
        current.done,p.done,p.percent,J.scanning=true,true,100,false
        p.failed=current.failed
        addon.CollectionsUI.Reload()
        if notify and addon.NotificationsUI then
            local title=("Coleções: Diário de Aventuras lido, %d montarias e %d aparências ligadas a chefes"):format(p.mounts,p.appearances)
            if p.failed>0 then title=title..(" · %d instâncias sem resposta"):format(p.failed) end
            local send=addon.NotificationsUI.Real or addon.NotificationsUI.Notify
            send({type="system",title=title})
        end
    end
    local function resumePage()
        if page and not page.publishing then
            if EJ_GetCurrentTier()~=page.tier then EJ_SelectTier(page.tier) end
            if selection~=page then
                EJ_SelectInstance(page.id)
                selection=page
                -- A seleção é indivisível. Se consumiu a fatia, retome já na leitura.
                if clock()>=deadline then return end
            end
            if page.diff and EJ_GetDifficulty()~=page.diff then EJ_SetDifficulty(page.diff) end
        end
        local ok,err=coroutine.resume(job,phase=="discover" and queue or page)
        if not ok then error(err) end
    end
    local function advance()
        if phase=="restore" or (page and page.publishing) then resumePage(); return end
        local tier,diff=EJ_GetCurrentTier(),EJ_GetDifficulty()
        local class,spec=EJ_GetLootFilter()
        local slot=C_EncounterJournal.GetSlotFilter()
        local ok,err=pcall(function()
            if page then
                watchSelection()
                if class~=0 or spec~=0 then EJ_SetLootFilter(0,0) end
                C_EncounterJournal.ResetSlotFilter()
            end
            resumePage()
        end)
        if tier and tier>0 and tier~=EJ_GetCurrentTier() then EJ_SelectTier(tier) end
        if diff and diff>0 and diff~=EJ_GetDifficulty() then EJ_SetDifficulty(diff) end
        if page then
            if class~=0 or spec~=0 then EJ_SetLootFilter(class,spec) end
            C_EncounterJournal.SetSlotFilter(slot)
        end
        if not ok then error(err) end
    end
    local last
    local function step()
        if current~=dbmap then return end
        if InCombatLockdown() or (EncounterJournal and EncounterJournal:IsShown()) then
            selection=nil
            if not p.paused then p.paused=true; addon.CollectionsUI.UpdateProgress() end
            last=nil; addon.Performance.Timer("JournalLoot.After",C_Timer.After,.5,step); return
        end
        p.paused=false
        local now=clock()
        if last then p.elapsed=p.elapsed+(now-last)/1000 end
        last=now
        if phase=="discover" and (EJ_GetNumTiers() or 0)==0 then
            retries=retries+1
            if retries<12 then addon.Performance.Timer("JournalLoot.After2",C_Timer.After,.5,step); return end
            current.failed=current.failed+1; finish(); return
        end
        -- Inclui preparação no prazo e reserva margem para restaurar filtros e reagendar.
        deadline=now+.45
        local ok,err=pcall(advance)
        if not ok then
            addon.DiagnosticAPI.Record("interface","journal_scan_failed",{message=tostring(err)},{stage="loot"})
            if page then page.failed=true else current.failed=current.failed+1; finish(); return end
        end
        if not ok or coroutine.status(job)=="dead" then
            if phase=="restore" then
                if current.done then finish(); return end
                phase,job="discover",coroutine.create(discover)
            else
                if page then
                    if page.failed then current.failed=current.failed+1 end
                    current.cursor=current.cursor+1
                end
                p.total=#queue
                if #queue==0 then current.failed=current.failed+1 end
                if current.cursor>=#queue then finish(); return end
                page=queue[current.cursor+1]
                p.number,p.name=current.cursor+1,page.name
                p.percent=math.floor(current.cursor*100/#queue)
                local completed=current.cursor-initial
                if completed>0 then p.eta=math.ceil(p.elapsed*(#queue-current.cursor)/completed) end
                phase,job="scan",coroutine.create(instanceJob)
                addon.CollectionsUI.UpdateProgress()
                if current.cursor%12==0 and addon.CollectionsUI.Partial then addon.CollectionsUI.Partial() end
            end
        end
        -- Inclui seleção e restauração no intervalo. Limita a média a cerca de 70 µs/quadro.
        local cost=math.max(0,clock()-now)
        local fps=math.max(1,GetFramerate and GetFramerate() or 30)
        local frames=math.max(cost/.07,cost>=1 and 26 or 1)
        addon.Performance.Timer("JournalLoot.AfterScan",C_Timer.After,frames/fps,step)
    end
    addon.Performance.Timer("JournalLoot.After4",C_Timer.After,2,step)
end

function J.Open(m)
    local d=m.drop
    if InCombatLockdown() or not d.encounter then return end
    if EncounterJournal_LoadUI() then
        EncounterJournal_OpenJournal(d.difficulty,d.instance,d.encounter,nil,nil,m.item,d.tier)
    end
end

function J.List() return keys or {},items or {} end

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
    if routes and routes.source then
        local src=C_TransmogCollection.GetAppearanceSourceInfo(routes.source)
        if not src or not src.itemLink then return end
        key=addon.AccountInventory.ItemString(src.itemLink)
        if not key then return end
    end
    local info=addon.AccountInventoryAPI.Info(key)
    if info.appearance~="tenho" and info.appearance~="faltando" then return end
    local d=quest or routes[1]
    J.Describe(d)
    local kind=info.classID==2 and "arma" or "armadura"
    local details=d.name.." · "..d.place
    if d.difficulty and GetDifficultyInfo then details=details.." · "..(GetDifficultyInfo(d.difficulty) or d.difficulty) end
    if quest then details=counts[d.frag].."/"..d.need.." fragmentos · "..details end
    return {id="t:"..key,item=id,link=addon.AccountInventory.Link(key),key=addon.ItemSearch.Fold(info.name),
        name=info.name,icon=info.icon,quality=info.quality,owned=info.appearance=="tenho",kind=kind,classes=d.classes or allowed(key),
        source=quest and "missão" or "chefe",sourceText=details,drop=d,routes=routes}
end
