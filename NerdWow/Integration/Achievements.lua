local _,addon=...
-- Serviço de conquistas da conta. A seleção de Coleções é um consumidor do catálogo.
local A={rows={},categories={}}
addon.Achievements=A
local S=addon.ItemSearch
local store,characters,tracking={}, {}, {}
local account={}
local listeners={}
-- Pedidos para o próximo lote de progresso: conquistas recém-ganhas e releitura de todo o catálogo filtrado.
local earned,everything={},false
A.stories={}
function A.Size(root)
    local function field(name,value)
        if type(value)~="string" then return 0 end
        return #('["'..name..'"] = "'..value..'",\r\n')
    end
    local n=field("accountAchievements",root.accountAchievements)
    for _,char in pairs(root.chars or {}) do
        n=n+field("achievementProgress",char.achievementProgress)+field("achievementTracks",char.achievementTracks)
    end
    return n
end
function A.Bytes()
    return store.Root and not store.ReadOnly() and A.Size(store.Root()) or 0
end
local alphabet="0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-"
local digits={}
for i=1,64 do digits[alphabet:byte(i)]=i-1 end
local function pack(n)
    local i=n%32+1
    if n<32 then return alphabet:sub(i,i) end
    return alphabet:sub(i+32,i+32)..pack(math.floor(n/32))
end

-- Diferença de ID, conclusão no bit baixo, pares índice/quantidade esparsos.
-- Critério concluído usa 1. Quantidade parcial usa quantidade + 1.
function A.Encode(data,pause)
    local ids,out={},{}
    for id in pairs(data) do ids[#ids+1]=id; if pause then pause() end end
    table.sort(ids)
    local last=0
    for _,id in ipairs(ids) do
        local row=data[id]
        if row.done or next(row.values) then
            local parts={}
            for i,v in pairs(row.values) do
                parts[#parts+1]=pack(i*2+(v==1 and 1 or 0))..(v==1 and "" or pack(v))
            end
            out[#out+1]=pack((id-last)*2+(row.done and 1 or 0))..pack(#parts)..table.concat(parts)
            last=id
        end
        if pause then pause() end
    end
    return table.concat(out)
end

function A.Decode(str,pause)
    local data,p,id={},1,0
    if type(str)~="string" then return data end
    local function read()
        local n,m=0,1
        while m<2^50 do
            local b=digits[str:byte(p)]
            if not b then return end
            p=p+1
            n=n+(b%32)*m
            if b<32 then return n end
            m=m*32
        end
    end
    while p<=#str do
        local delta,count=read(),read()
        if not delta or not count or count>#str-p+1 then return {} end
        id=id+math.floor(delta/2)
        local row={done=delta%2==1,values={}}
        for i=1,count do
            local key=read()
            if not key then return {} end
            row.values[math.floor(key/2)]=key%2==1 and 1 or read()
        end
        data[id]=row
        if pause then pause() end
    end
    return data
end

local function snapshot(guid)
    if not store.Root or store.ReadOnly() then return end
    return store.Root().chars[guid]
end
function A.Progress(m,c)
    if m.example then return m.example[m.account and "aurora" or c.guid] end
    if m.account then return account[m.achievement] end
    local data=characters[c.guid]
    if not data then return end
    return data[m.achievement] or {values={},done=false}
end
function A.Tracked(m,c)
    local set=m.example and m.example.tracks or tracking[c.guid]
    return set and set[m.achievement]~=nil
end
function A.TrackingCount(chars)
    local ids={}
    for _,c in ipairs(chars) do for id in pairs(tracking[c.guid] or {}) do ids[id]=true end end
    local count=0
    for _ in pairs(ids) do count=count+1 end
    return count
end
function A.Track(m,c)
    local char=snapshot(c.guid)
    if not m.example and not char then return end
    local set=m.example and m.example.tracks or tracking[c.guid] or {}
    local id=m.achievement
    if set[id] then set[id]=nil else set[id]={done=true,values={}} end
    if not m.example then
        tracking[c.guid]=set
        char.achievementTracks=next(set) and A.Encode(set) or nil
    end
end

function A.Fraction(criteria,row)
    if not row then return 0 end
    if row.done then return 1 end
    local total=0
    for i,criterion in ipairs(criteria) do
        local v=row.values[i]
        if v then total=total+(v==1 and 1 or math.min(1,(v-1)/criterion.need)) end
    end
    return total/math.max(1,#criteria)
end
function A.SortKey(m,mode)
    if mode==1 then return m.owned and 1 or -m.fraction end
    if mode==2 then return -m.points end
    return m.key
end

local function slug(s) return S.Fold(s):gsub("%s+","-") end
function A.Filter(query,chars)
    local words,who,cat={}
    for t in S.Fold(query):gmatch("%S+") do
        if t:sub(1,1)=="@" then who=t:sub(2)
        elseif t:sub(1,4)=="cat:" then cat=t:sub(5)
        else words[#words+1]=t end
    end
    local tree,err=S.Parse(table.concat(words," "))
    return function(m)
        if err or (cat and not slug(m.path):find(cat,1,true)) then return false end
        if #words>0 and not S.Match(tree,{name=m.hay}) then return false end
        if not who then return true end
        if m.account then return false end
        for _,c in ipairs(chars) do
            if S.Fold(c.name):find(who,1,true)==1 and (not m.faction or c.faction==m.faction) then
                local progress=A.Progress(m,c)
                if progress and not progress.done then return true end
            end
        end
        return false
    end,err
end
function A.Suggest(query,chars)
    local tail=S.Fold(query):match("%S*$")
    local out={}
    local function add(v) if S.Fold(v):find(tail,1,true)==1 then out[#out+1]=v end end
    for _,c in ipairs(chars) do add("@"..c.name) end
    for _,v in ipairs(A.categories) do add("cat:"..slug(v)) end
    add("-palavra")
    return out
end

function A.Reward(id,text)
    local item=C_AchievementInfo.GetRewardItemID(id)
    if item and item>0 then
        local mount=C_MountJournal.GetMountFromItem(item)
        if mount and mount>0 then return "Montaria",item,mount end
        if C_PetJournal.GetPetInfoByItemID(item) then return "Mascote",item end
        local toy=C_ToyBox.GetToyInfo(item)
        if toy and toy>0 then return "Brinquedo",item end
        local appearance=C_TransmogCollection.GetItemInfo("item:"..item)
        if appearance and appearance>0 then return "Aparência",item end
    end
    if not text or text=="" then return end
    local label=S.Fold(text)
    for _,pair in ipairs({{"titulo","Título"},{"title","Título"},{"montaria","Montaria"},{"mount","Montaria"},
        {"mascote","Mascote"},{"pet","Mascote"},{"brinquedo","Brinquedo"},{"toy","Brinquedo"},
        {"aparencia","Aparência"},{"appearance","Aparência"},{"transmog","Aparência"}}) do
        if label:find("^"..pair[1].."%f[%A]") then return pair[2],item end
    end
end
function A.Target(m)
    if m.mount then return 1,m.mount end
    if m.rewardKind=="Aparência" and m.rewardItem then return 2,m.rewardItem end
end
function A.Open(id)
    if not InCombatLockdown() then ShowAchievementFrameForAchievement(id) end
end

function A.Category(id)
    local parts,seen={},{}
    local collections=false
    while id and id>0 and not seen[id] do
        seen[id]=true
        local name,parent=GetCategoryInfo(id)
        if not name then break end
        table.insert(parts,1,name)
        if name==rawget(_G,"COLLECTIONS") or S.Fold(name)=="colecoes" or name=="Collections" then collections=true end
        id=parent
    end
    return parts[#parts] or "",table.concat(parts," / "),collections
end

-- O retorno padrão não especifica facção. Só aceitar restrições explícitas.
local function faction(description)
    local text=S.Fold(description or "")
    for _,token in ipairs({"apenas para a alianca","somente para a alianca","alliance only"}) do
        if text:find(token,1,true) then return "Alliance" end
    end
    for _,token in ipairs({"apenas para a horda","somente para a horda","horde only"}) do
        if text:find(token,1,true) then return "Horde" end
    end
end

-- Tipos de critério de GetAchievementCriteriaInfo: 27 = concluir a missão asset; 8 = obter a conquista asset.
A.CRITERIA_QUEST,A.CRITERIA_ACHIEVEMENT=27,8
-- 0.59.0 (Histórias): além das recompensas e da categoria Coleções, entram as conquistas de missão (algum critério do
-- tipo 27) e as metaconquistas (tipo 8); a varredura completa só mantém a meta cujas conquistas incluem uma história.
-- m.chapters[i] guarda, na ordem dos critérios, a missão (quest) ou a conquista (sub) de cada capítulo.
function A.Read(id,category,path,includeAll,pause)
    local _,name,points,done,_,_,_,description,flags,icon,reward,guild,personal,_,stat=GetAchievementInfo(id)
    if not name or guild or stat then return end
    local kind,item,mount=A.Reward(id,reward)
    local shared=bit.band(flags or 0,ACHIEVEMENT_FLAGS_ACCOUNT)~=0
    local m={id="a:"..id,achievement=id,category=category,path=path,source=category,name=name,
        description=description or "",reward=reward or "",rewardKind=kind,rewardItem=item,mount=mount,points=points or 0,
        account=shared,owned=done,icon=icon,criteria={}}
    local row={done=personal or (shared and done) or false,values={}}
    local text={name,m.description,path,m.reward}
    if pause then pause() end
    for i=1,GetAchievementNumCriteria(id) do
        if pause then pause() end
        local title,kindID,complete,quantity,need,_,_,asset=GetAchievementCriteriaInfo(id,i)
        if kindID==A.CRITERIA_QUEST and type(asset)=="number" and asset>0 then
            m.quests=m.quests or {}
            m.quests[asset]=title or true
            m.chapters=m.chapters or {}
            m.chapters[i]={quest=asset}
        elseif kindID==A.CRITERIA_ACHIEVEMENT and type(asset)=="number" and asset>0 then
            m.chapters=m.chapters or {}
            m.chapters[i]={sub=asset}
            m.meta=true
        end
        if title then
            text[#text+1]=title
            m.criteria[i]={name=title,need=math.max(1,need or 1)}
            if complete then row.values[i]=1
            elseif quantity and quantity>0 then row.values[i]=math.floor(quantity)+1 end
        else m.criteria[i]={name="Critério "..i,need=1} end
    end
    if not includeAll and not kind and not m.quests and not m.meta then return end
    -- Textos de busca só para o que fica: a maior parte do catálogo do jogo é descartada acima.
    m.key,m.faction,m.hay=S.Fold(name),faction(description),table.concat(text," ")
    m.story=m.quests~=nil
    return m,row
end

-- O catálogo já contém apenas Coleções, recompensas e Histórias. Um evento de
-- critério não precisa consultar categorias, nomes, recompensas ou montarias.
local function progress(pause)
    local me=addon.AccountInventoryAPI.Me()
    local char=me and snapshot(me.guid)
    if not char then return end
    local own=characters[me.guid] or {}
    local changes,tracked={},earned
    local all=everything or A.ViewActive and A.ViewActive()
    earned,everything={},false
    if not all then
        for _,set in pairs(tracking) do
            for id in pairs(set) do tracked[id]=true; pause() end
        end
    end
    local function read(m)
        local id=m.achievement
        local data=m.account and account or own
        local old=data[id]
        local _,name,_,done,_,_,_,_,_,_,_,_,personal=GetAchievementInfo(id)
        if name then
            local row={done=personal or (m.account and done) or false,values={}}
            local changed=not old or old.done~=row.done or m.owned~=done
            for i=1,#m.criteria do
                pause()
                local title,_,complete,quantity=GetAchievementCriteriaInfo(id,i)
                if title then
                    if complete then row.values[i]=1
                    elseif quantity and quantity>0 then row.values[i]=math.floor(quantity)+1 end
                end
                if old and old.values[i]~=row.values[i] then changed=true end
            end
            if changed then
                local fraction=done and 1 or A.Fraction(m.criteria,row)
                if not m.account and not done then
                    for guid,other in pairs(characters) do
                        if guid~=me.guid then fraction=math.max(fraction,A.Fraction(m.criteria,other[id])) end
                        pause()
                    end
                end
                changes[#changes+1]={m=m,data=data,row=row,done=done,fraction=fraction}
            end
        end
    end
    for _,m in ipairs(A.rows) do
        if all or m.story or tracked[m.achievement] then read(m) end
        pause()
    end
    if #changes==0 then return end
    local personal,shared=false,false
    for _,c in ipairs(changes) do
        c.data[c.m.achievement]=c.row
        c.m.owned,c.m.fraction=c.done,c.fraction
        if c.m.account then shared=true else personal=true end
        pause()
    end
    characters[me.guid]=own
    if personal then char.achievementProgress=A.Encode(own,pause) end
    if shared then store.Root().accountAchievements=A.Encode(account,pause) end
    if A.changed then A.changed() end
    for _,listener in ipairs(listeners) do listener() end
end

local function scan(pause)
    local me=addon.AccountInventoryAPI.Me()
    if not me or not snapshot(me.guid) then return end
    for _,c in ipairs(store.Characters()) do
        local char=snapshot(c.guid)
        if char.achievementProgress and not characters[c.guid] then
            characters[c.guid]=A.Decode(char.achievementProgress,pause)
        end
        if not tracking[c.guid] then tracking[c.guid]=A.Decode(char.achievementTracks,pause) end
    end
    local rows,categories,visited,seen,own,shared={},{},{},{},{},{}
    local function visit(id,label,path,collection)
        local m,row=A.Read(id,label,path,collection,pause)
        if m then
            m.collection=collection or nil
            rows[#rows+1]=m
            if m.account then shared[id]=row else own[id]=row end
            m.fraction=m.owned and 1 or A.Fraction(m.criteria,row)
            if not m.account and not m.owned then
                for guid,data in pairs(characters) do
                    if guid~=me.guid then m.fraction=math.max(m.fraction,A.Fraction(m.criteria,data[id])) end
                    pause()
                end
            end
        end
        pause()
    end
    do
        for _,cat in ipairs(GetCategoryList()) do
            local label,path,collection=A.Category(cat)
            for i=1,GetCategoryNumAchievements(cat) do
                local id=GetAchievementInfo(cat,i)
                if id and not visited[id] and rawget(_G,"GetPreviousAchievement") then
                    for depth=1,100 do
                        local prev=GetPreviousAchievement(id)
                        pause()
                        if not prev or prev<=0 or visited[prev] then break end
                        id=prev
                    end
                end
                while id and id>0 and not visited[id] do
                    visited[id]=true
                    visit(id,label,path,collection)
                    id=rawget(_G,"GetNextAchievement") and GetNextAchievement(id)
                end
                pause()
            end
        end
    end
    if #rows==0 then return end
    -- Meta sem recompensa e fora de Coleções só fica quando alguma conquista dela é uma história (capítulos em conquistas).
    local byID={}
    for _,m in ipairs(rows) do byID[m.achievement]=m; pause() end
    local kept={}
    for _,m in ipairs(rows) do
        if m.meta and not m.story then
            local story=m.storyMeta
            if not story then
                for _,chapter in pairs(m.chapters) do
                    local sub=chapter.sub and byID[chapter.sub]
                    if sub and sub.story then story=true; break end
                end
            end
            if story then m.story,m.storyMeta=true,true end
        end
        if m.story or m.rewardKind or m.collection then kept[#kept+1]=m
        else own[m.achievement],shared[m.achievement]=nil,nil end
        pause()
    end
    rows=kept
    for _,m in ipairs(rows) do
        if not seen[m.category] then categories[#categories+1]=m.category; seen[m.category]=true end
        pause()
    end
    -- Algumas recompensas trazem só o nome localizado da montaria.
    local missing={}
    for _,m in ipairs(rows) do
        if m.rewardKind=="Montaria" and not m.mount then
            local name=S.Fold(m.reward):match(":%s*(.+)$")
            if name then missing[name]=m end
        end
        pause()
    end
    if next(missing) then
        for _,mount in ipairs(C_MountJournal.GetMountIDs()) do
            local name=C_MountJournal.GetMountInfoByID(mount)
            local m=name and missing[S.Fold(name)]
            if m then m.mount=mount end
            pause()
        end
    end
    local a,b=A.Encode(own,pause),A.Encode(shared,pause)
    local char=snapshot(me.guid)
    if not char then return end
    if char.achievementProgress~=a then char.achievementProgress=a end
    if store.Root().accountAchievements~=b then store.Root().accountAchievements=b end
    characters[me.guid],account=own,shared
    table.sort(categories)
    local links,chapters,achievements={},{},{}
    local stories={}
    for _,m in ipairs(rows) do
        if m.story then stories[#stories+1]=m end
        if m.quests then
            for id,chapter in pairs(m.quests) do
                links[id]=m.achievement
                chapters[id]=type(chapter)=="string" and chapter or nil
                local linked=achievements[id] or {}
                linked[#linked+1]=m
                achievements[id]=linked
                pause()
            end
        end
        pause()
    end
    A.rows,A.categories,A.stories=rows,categories,stories
    A.questLinks,A.questChapters,A.questAchievements=links,chapters,achievements
    if A.changed then A.changed() end
    for _,listener in ipairs(listeners) do listener() end
end

-- Progresso da conquista na conta: o da conta (conquista do Bando de Guerra) ou o do personagem conectado.
function A.StoryProgress(m)
    if m.example then return m.example.aurora end
    if m.account then return account[m.achievement] end
    local me=addon.AccountInventoryAPI.Me()
    local data=me and characters[me.guid]
    return data and data[m.achievement]
end
-- Janela aberta à espera do catálogo: a descoberta deixa o ritmo de repouso enquanto fn devolver verdadeiro.
local demands={}
function A.Demand(fn) demands[#demands+1]=fn end
local function awaited()
    if A.ViewActive and A.ViewActive() then return true end
    if #A.rows>0 then return false end
    for _,fn in ipairs(demands) do if fn() then return true end end
    return false
end
-- Quem mais precisa saber de uma varredura concluída (Histórias grava as missões concluídas de cada personagem).
function A.Subscribe(fn)
    if type(fn)~="function" then error("A.Subscribe exige uma função") end
    listeners[#listeners+1]=fn
end

function A.Initialize(db)
    store=db
    if db.ReadOnly() or not rawget(_G,"GetCategoryList") then return end
    local events=CreateFrame("Frame")
    local discovery,criteria,waiting,job,paused,entered
    local deadline
    local function budget()
        if debugprofilestop()>=deadline then coroutine.yield() end
    end
    -- O prazo da fatia não interrompe uma chamada do jogo. Em repouso, o intervalo desconta o custo real e limita a média
    -- a cerca de 70 µs por quadro, como em JournalLoot. O teto de 300 quadros impede que um engasgo isolado pare a leitura.
    local function interval(cost)
        if awaited() then return .06 end
        local fps=math.max(1,GetFramerate and GetFramerate() or 30)
        return math.max(.06,math.min(300,cost/.07)/fps)
    end
    local function step()
        waiting=false
        if InCombatLockdown() then paused=true; return end
        if not job then
            if discovery then
                discovery=false
                job=coroutine.create(scan)
            elseif criteria and #A.rows>0 then
                criteria=false
                job=coroutine.create(progress)
            else return end
        end
        local start=debugprofilestop()
        deadline=start+.35
        local ok,err=coroutine.resume(job,budget)
        if not ok or coroutine.status(job)=="dead" then
            job=nil
            if not ok then addon.DiagnosticAPI.Record("interface","achievement_scan_failed",{message=tostring(err)},{stage="achievements"}) end
            -- A lista chegou durante uma descoberta vazia: ler de novo.
            if #A.rows==0 and everything then discovery,everything=true,false end
        end
        if job or discovery or (criteria and #A.rows>0) then
            waiting=true
            addon.Performance.Timer("Achievements.After3",C_Timer.After,job and interval(debugprofilestop()-start) or discovery and .5 or 10,step)
        end
    end
    local function request(_,event,id)
        if event=="PLAYER_REGEN_ENABLED" then
            if not paused then return end
            paused=false
        elseif event=="CRITERIA_UPDATE" then
            if criteria or (#A.rows==0 and not job and not discovery) then return end
            criteria=true
        elseif event~="PLAYER_ENTERING_WORLD" and (#A.rows>0 or job) then
            -- O catálogo não muda na sessão. A lista recebida e a conquista ganha só atualizam o progresso.
            if event=="ACHIEVEMENT_EARNED" and type(id)=="number" then earned[id]=true else everything=true end
            criteria=true
        else
            if event=="PLAYER_ENTERING_WORLD" then
                if entered then return end
                entered=true
            end
            discovery=true
        end
        if waiting or paused or (job and event~="PLAYER_REGEN_ENABLED") then return end
        waiting=true
        addon.Performance.Timer("Achievements.After",C_Timer.After,(job or discovery or event=="PLAYER_REGEN_ENABLED") and .5 or 10,step)
    end
    function A.RequestProgress() request(nil,"CRITERIA_UPDATE") end
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","CRITERIA_UPDATE","ACHIEVEMENT_EARNED","RECEIVED_ACHIEVEMENT_LIST","PLAYER_REGEN_ENABLED"}) do events:RegisterEvent(event) end
    events:SetScript("OnEvent",addon.Performance.Wrap("Achievements.OnEvent",request))
end

function A.RewardRow(item)
    local key=tostring(item)
    local info=addon.AccountInventoryAPI.Info(key)
    if not info.name then return end
    return {id="t:"..key,item=item,kind=info.classID==2 and "arma" or "armadura",
        link=addon.AccountInventory.Link(key),name=info.name,key=S.Fold(info.name),icon=info.icon,
        owned=info.appearance=="tenho",source="conquista",sourceText="Recompensa de conquista",
        drop={quest=true,name="Conquista",place="Recompensa"}}
end

function A.Fixture()
    local function example(id,title,cat,points,desc,rw,mount,item,owned)
        local progress={tracks={},aurora={values={[1]=1,[2]=6},done=owned},bruma={values={},done=owned}}
        return {achievement=id,id="a:"..id,example=progress,source=cat,category=cat,path="Coleções / "..cat,
            name=title,key=S.Fold(title),hay=title.." "..cat.." "..desc,description=desc,reward=rw,
            rewardKind=mount and "Montaria" or "Aparência",rewardItem=item,mount=mount,
            account=id==2,faction=id==1 and "Alliance" or nil,owned=owned,points=points,
            icon=mount and 132261 or 135274,fraction=owned and 1 or .75,
            criteria={{name="Descobrir a trilha",need=1},{name="Reunir emblemas",need=10}}}
    end
    return {example(1,"Asas da alvorada","Montarias",25,"Complete a jornada pelo vale.","Cinzas de Al'ar",183),
        example(2,"Guarda-roupa de gala","Aparências",10,"Reúna as peças da festa.","Lâmina da Aurora",nil,1,true)}
end
