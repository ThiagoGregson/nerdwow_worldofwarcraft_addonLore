local _,addon=...
local Q,S={},addon.ItemSearch
addon.QuestRegister=Q
local db,cache,pending={}, {}, {}
local items={}
local alphabet="0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-"
local digits={}
for i=1,64 do digits[alphabet:byte(i)]=i-1 end
local function number(n)
    return type(n)=="number" and n>=0 and n<2^48 and math.floor(n) or 0
end

-- Sequência de inteiros sem sinal em grupos de cinco bits, sem escapes.
function Q.Encode(rows)
    local out={}
    local function put(n)
        n=number(n)
        repeat
            local i=n%32+1+(n>=32 and 32 or 0)
            out[#out+1]=alphabet:sub(i,i)
            n=math.floor(n/32)
        until n==0
    end
    for _,v in ipairs(rows) do
        put(v.id); put(v.zone); put(v.kind)
        put((v.ready and 1 or 0)+(v.complete and 2 or 0)+(v.tracked and 4 or 0)+
            (v.xp>0 and 8 or 0)+(v.money>0 and 16 or 0))
        if v.xp>0 then put(v.xp) end
        if v.money>0 then put(v.money) end
        put(#v.objectives)
        for _,o in ipairs(v.objectives) do
            put(o.total*2+(o.done and 1 or 0)); put(o.have)
        end
        put(#v.rewards)
        for _,r in ipairs(v.rewards) do put(r.id); put(r.count*4+(r.currency and 2 or 0)+(r.choice and 1 or 0)) end
    end
    return table.concat(out)
end

local function decode(str)
    local rows,p={},1
    local function get()
        local n,m=0,1
        for i=1,10 do
            local d=assert(digits[str:byte(p)],"quest_digit")
            p=p+1
            n=n+d%32*m
            if d<32 then return n end
            m=m*32
        end
        error("quest_range")
    end
    while p<=#str do
        local v={id=get(),zone=get(),kind=get(),objectives={},rewards={}}
        local flags=get()
        v.ready,v.complete,v.tracked=flags%2==1,flags%4>=2,flags%8>=4
        v.xp=flags%16>=8 and get() or 0
        v.money=flags>=16 and get() or 0
        for i=1,get() do
            local value=get()
            v.objectives[i]={total=math.floor(value/2),done=value%2==1,have=get()}
        end
        for i=1,get() do
            local id,value=get(),get()
            v.rewards[i]={id=id,count=math.floor(value/4),currency=value%4>=2,choice=value%2==1}
        end
        rows[#rows+1]=v
    end
    return rows
end
function Q.Decode(str)
    if type(str)~="string" then return {} end
    local ok,rows=pcall(decode,str)
    if ok then return rows end
    addon.DiagnosticAPI.Record("interface","quest_decode_failed",{message=tostring(rows)},{stage="qlog"})
    return {}
end
function Q.Size(root)
    local n=0
    for _,char in pairs(root.chars or {}) do
        if char.questLog then n=n+#('["questLog"] = "'..char.questLog..'",\r\n') end
    end
    return n
end
function Q.Bytes() return db.Root and not db.ReadOnly() and Q.Size(db.Root()) or 0 end

local function rewards(v,count,get,choice)
    if not count or not get then return end
    for i=1,count(v.id) or 0 do
        local _,_,amount,_,_,item=get(i,v.id)
        if item and item>0 then
            v.rewards[#v.rewards+1]={id=item,count=number(amount),choice=choice}
        end
    end
end
function Q.Read(info)
    local id,L=info.questID,C_QuestLog
    local v={id=id,zone=number(GetQuestUiMapID(id)),kind=number(info.questClassification),
        complete=L.IsComplete(id),ready=L.ReadyForTurnIn(id),tracked=L.GetQuestWatchType(id)~=nil,
        xp=number(GetQuestLogRewardXP(id)),money=number(GetQuestLogRewardMoney(id)),objectives={},rewards={}}
    local list=L.GetQuestObjectives(id)
    for i,o in ipairs(list or {}) do
        v.objectives[i]={done=o.finished,have=number(o.numFulfilled),total=number(o.numRequired)}
    end
    rewards(v,GetNumQuestLogRewards,GetQuestLogRewardInfo,false)
    rewards(v,GetNumQuestLogChoices,GetQuestLogChoiceInfo,true)
    if L.GetQuestRewardCurrencies then
        for _,r in ipairs(L.GetQuestRewardCurrencies(id) or {}) do
            if number(r.currencyID)>0 then
                v.rewards[#v.rewards+1]={id=r.currencyID,count=number(r.totalRewardAmount),currency=true}
            end
        end
    end
    cache[id]={title=info.title,objectives=list}
    return v
end
function Q.Text(id,need)
    local t=cache[id] or {}
    if not t.title or not t.objectives then
        t.title=t.title or C_QuestLog.GetTitleForQuestID(id)
        t.objectives=t.objectives or C_QuestLog.GetQuestObjectives(id)
        cache[id]=t
    end
    if not t.title or need and need>0 and not (t.objectives and t.objectives[1]) then
        if pending[id]==nil then
            pending[id]=true
            C_QuestLog.RequestLoadQuestByID(id)
        end
    end
    return t.title or (pending[id]==false and "Missão #"..id or "Carregando…"),t.objectives or {}
end
-- 0.59.0 (Histórias e Conta): título de qualquer missão, do cache do cliente; sem pedido ao servidor, a não ser com
-- request (só as linhas visíveis pedem: as histórias citam milhares de missões). Sem título ainda: nil.
function Q.Title(id,request)
    local t=cache[id]
    if t and t.title then return t.title end
    local L=rawget(_G,"C_QuestLog")
    local title=L and L.GetTitleForQuestID and L.GetTitleForQuestID(id)
    if type(title)=="string" and title~="" then
        t=t or {}; t.title=title; cache[id]=t
        return title
    end
    if request and pending[id]==nil and L and L.RequestLoadQuestByID then
        pending[id]=true
        L.RequestLoadQuestByID(id)
    end
end
function Q.Description(id)
    local t=cache[id]
    if t and t.description then return t.description end
    local log=C_QuestLog
    local index=log and log.GetLogIndexForQuestID and log.GetLogIndexForQuestID(id)
    if index and index>0 and GetQuestLogQuestText then
        local description=GetQuestLogQuestText(index)
        if type(description)=="string" and description~="" then
            t=t or {}; cache[id]=t; t.description=description
            return description
        end
    end
end
function Q.Achievement(v)
    return v.achievement or (addon.Achievements.questLinks and addon.Achievements.questLinks[v.id])
end
function Q.Zone(id)
    local map=id>0 and C_Map.GetMapInfo(id)
    return map and map.name or "Zona não informada"
end
function Q.Kind(id)
    local info=QuestUtil and QuestUtil.GetQuestClassificationInfo and QuestUtil.GetQuestClassificationInfo(id)
    return info and info.text or "Normal"
end
function Q.Watch(id)
    if InCombatLockdown() or not C_QuestLog.IsOnQuest(id) then return false end
    if C_QuestLog.GetQuestWatchType(id)~=nil then
        local ok=C_QuestLog.RemoveQuestWatch(id)
        if ok and C_SuperTrack.GetSuperTrackedQuestID()==id then C_SuperTrack.SetSuperTrackedQuestID(0) end
        return ok
    end
    local ok=C_QuestLog.AddQuestWatch(id)
    if ok then C_SuperTrack.SetSuperTrackedQuestID(id) end
    return ok
end
function Q.Map(id)
    if InCombatLockdown() or not C_QuestLog.IsOnQuest(id) then return false end
    QuestMapFrame_OpenToQuestDetails(id)
    return true
end
function Q.RewardName(r)
    if r.currency then
        local info=C_CurrencyInfo.GetCurrencyInfo(r.id)
        return info and info.name or "Moeda #"..r.id
    end
    local name=C_Item.GetItemNameByID(r.id)
    if not name and items[r.id]==nil then
        items[r.id]=true
        C_Item.RequestLoadItemDataByID(r.id)
    end
    return name or (items[r.id]==false and "Item #"..r.id or "Carregando…")
end
function Q.AchievementLinks(v)
    local out={}
    local A=addon.Achievements
    local ach=Q.Achievement(v)
    local linked=A.questAchievements and A.questAchievements[v.id]
    if linked then
        for _,m in ipairs(linked) do
            local chapter=m.quests[v.id]
            out[#out+1]={tab=3,id=m.achievement,title=m.name,model=m,chapter=type(chapter)=="string" and chapter or nil}
        end
    elseif ach then
        local name
        for _,entry in ipairs(addon.Achievements.rows or {}) do if entry.achievement==ach then name=entry.name; break end end
        out[1]={tab=3,id=ach,title=name or "Conquista"}
    end
    return out
end
function Q.Links(v)
    local out=Q.AchievementLinks(v)
    for _,r in ipairs(v.rewards) do
        local mount=not r.currency and C_MountJournal.GetMountFromItem(r.id)
        if mount and mount>0 then out[#out+1]={tab=1,id=mount,title="Montaria"}
        elseif not r.currency and number(C_TransmogCollection.GetItemInfo("item:"..r.id))>0 then
            out[#out+1]={tab=2,id=r.id,title="Aparência"}
        end
    end
    return out
end
function Q.LinkProgress(link,v)
    if link.need then return link.have/link.need,link.have,link.need end
    if not link.model or not v.guid then return end
    local A=addon.Achievements
    local criteria=link.model.criteria
    local progress=A.Progress(link.model,v)
    if not progress or #criteria==0 then return end
    local complete=0
    for i,criterion in ipairs(criteria) do
        local count=progress.values[i]
        if progress.done or count and (count==1 or count-1>=criterion.need) then complete=complete+1 end
    end
    return A.Fraction(criteria,progress),complete,#criteria
end
function Q.Open(link)
    if not InCombatLockdown() and addon.CollectionsUI.Toggle(true) then
        addon.CollectionsUI.SetTab(link.tab,link.id)
        return true
    end
end

local function slug(text) return S.Fold(text):gsub("%s+","-") end
function Q.Filter(query,mode)
    local words,who,zone,kind,ready={}
    for token in S.Fold(query):gmatch("%S+") do
        local key,value=token:match("^(%a+):(.+)")
        if token:sub(1,1)=="@" then who=token:sub(2)
        elseif key=="zona" or key=="z" then zone=value
        elseif key=="tipo" or key=="t" then kind=value
        elseif token=="pronta" or token=="prontas" then ready=true
        else words[#words+1]=token end
    end
    local tree,err=S.Parse(table.concat(words," "))
    return function(v)
        if err or (ready or mode==2) and not v.ready or mode==3 and not v.tracked or
            mode==4 and not Q.Achievement(v) or mode==5 and not v.project then return false end
        if who and not S.Fold(v.name):find(who,1,true) then return false end
        if zone and not slug(v.area):find(zone,1,true) then return false end
        if kind and not slug(v.type):find(kind,1,true) then return false end
        return #words==0 or S.Match(tree,{name=v.title.." "..v.area.." "..v.type.." "..(v.hay or "")})
    end,err
end

function Q.List(fixture,query,mode,pause)
    local rows,group,suggestions,seen={},{},{},{}
    local tail=S.Fold(query):match("%S*$")
    local function suggest(value)
        if not seen[value] and S.Fold(value):find(tail,1,true)==1 then
            suggestions[#suggestions+1]=value; seen[value]=true
        end
    end
    suggest("prontas"); suggest("zona:"); suggest("tipo:")
    local match,err=Q.Filter(query,mode)
    local baseMatch=Q.Filter(query,1)
    local me=not fixture and addon.AccountInventoryAPI.Me()
    local stats={all=0,ready=0,tracked=0,ach=0,project=0,people={},names={},classes={},colors={},holders={},achievements=0,status={0,0,0,0,0}}
    local achievements={}
    local function add(v)
        stats.all=stats.all+1
        if v.ready then stats.ready=stats.ready+1 end
        if v.tracked then stats.tracked=stats.tracked+1 end
        local ach=Q.Achievement(v)
        if ach then
            stats.ach=stats.ach+1
            if not achievements[ach] then stats.achievements=stats.achievements+1; achievements[ach]=true end
        end
        if v.project then stats.project=stats.project+1 end
        if baseMatch(v) then
            local flags={true,v.tracked,v.ready,ach~=nil,v.project}
            for i=1,5 do if flags[i] then stats.status[i]=stats.status[i]+1 end end
        end
        if not stats.people[v.name] then stats.names[#stats.names+1]=v.name end
        stats.people[v.name]=(stats.people[v.name] or 0)+1
        local holders=stats.holders[v.id] or {}
        holders[#holders+1]=v
        stats.holders[v.id]=holders
        if v.class then stats.classes[v.name]=v.class end
        suggest("@"..v.name); suggest("zona:"..slug(v.area)); suggest("tipo:"..slug(v.type))
        if match(v) then
            local row=group[v.id]
            if not row then
                row={id=v.id,name=v.title,title=v.title,holders={}}
                group[v.id]=row; rows[#rows+1]=row
            end
            table.insert(row.holders,v.current and 1 or #row.holders+1,v)
        end
        pause()
    end
    if fixture then
        if fixture.people then
            for _,person in ipairs(fixture.people) do
                stats.names[#stats.names+1]=person.name
                stats.people[person.name]=0
                stats.classes[person.name]=person.class
                stats.colors[person.name]=person.classColor
            end
        end
        for _,v in ipairs(fixture) do add(v) end
        if fixture.achievementCount then stats.achievements=fixture.achievementCount end
    elseif not db.ReadOnly() then
        for _,c in ipairs(db.Characters()) do
            local char=db.Root().chars[c.guid]
            for _,v in ipairs(Q.Decode(char and char.questLog)) do
                v.current=me and me.guid==c.guid
                v.name,v.realm,v.class,v.guid=c.name,c.realm,c.class,c.guid
                v.title,v.texts=Q.Text(v.id,#v.objectives)
                v.area,v.type=Q.Zone(v.zone),Q.Kind(v.kind)
                v.chapter=addon.Achievements.questChapters and addon.Achievements.questChapters[v.id]
                local text={}
                for _,o in ipairs(v.texts) do text[#text+1]=o.text end
                v.hay=table.concat(text," ")
                add(v)
            end
            pause()
        end
    end
    return rows,suggestions,err,stats
end

function Q.Initialize(inventory)
    db=inventory
    local L=rawget(_G,"C_QuestLog")
    if db.ReadOnly() or not L or not L.GetNumQuestLogEntries or not L.GetInfo or not rawget(_G,"C_Timer") then return end
    local scheduled,dirty,running,refresh
    local function notify()
        if refresh then return end
        refresh=true
        addon.Performance.Timer("QuestRegister.After",C_Timer.After,.25,function() refresh=false; addon.QuestWindow.Reload() end)
    end
    local function request()
        dirty=true
        if scheduled or running then return end
        scheduled=true
        addon.Performance.Timer("QuestRegister.After2",C_Timer.After,.25,function()
            scheduled=false
            if InCombatLockdown() then return end
            local me=addon.AccountInventoryAPI.Me()
            if not me then return end
            if not db.Root().chars[me.guid] then db.SetCharacter(me.guid,me,GetServerTime()) end
            running,dirty=true,false
            local rows,index={},1
            local count=L.GetNumQuestLogEntries()
            local step
            local function scan()
                if InCombatLockdown() then running=false; dirty=true; return end
                local start=debugprofilestop()
                while index<=count do
                    local info=L.GetInfo(index)
                    if info and not info.isHeader and not info.isHidden and info.questID and info.questID>0 then
                        rows[#rows+1]=Q.Read(info)
                    end
                    index=index+1
                    if debugprofilestop()-start>=2 then addon.Performance.Timer("QuestRegister.After3",C_Timer.After,0,step); return end
                end
                running=false
                if count~=L.GetNumQuestLogEntries() then request(); return end
                local char=db.Root().chars[me.guid]
                local value=Q.Encode(rows)
                if char and char.questLog~=value then char.questLog=value; notify() end
                if dirty then request() end
            end
            step=function()
                local ok,fault=addon.DiagnosticAPI.Try(scan)
                if not ok then
                    running=false
                    addon.DiagnosticAPI.Record("interface","quest_read_failed",fault,{stage="qlog"})
                end
            end
            step()
        end)
    end
    local frame=CreateFrame("Frame")
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","QUEST_LOG_UPDATE","QUEST_WATCH_UPDATE","QUEST_WATCH_LIST_CHANGED",
        "QUEST_DATA_LOAD_RESULT","ITEM_DATA_LOAD_RESULT","PLAYER_REGEN_ENABLED"}) do frame:RegisterEvent(event) end
    frame:SetScript("OnEvent",addon.Performance.Wrap("QuestRegister.OnEvent",function(_,event,id)
        if event=="ITEM_DATA_LOAD_RESULT" then
            if items[id] then items[id]=false; notify() end
        elseif event=="QUEST_DATA_LOAD_RESULT" then
            if pending[id] then cache[id]=nil; pending[id]=false; notify() end
        elseif event~="PLAYER_REGEN_ENABLED" or dirty then request() end
    end))
end

function Q.Fixture()
    local function example(id,title,name,current,ready)
        return {id=id,title=title,name=name,current=current,tracked=current,ready=ready,complete=ready,
            area="Vale das Flores Eternas",type="Campanha",reward="10 de ouro · 350 EXP",
            objectives={{done=ready,have=ready and 5 or 3,total=5},{done=true,have=1,total=1}},
            texts={{text="Recuperar os pergaminhos"},{text="Visitar o santuário"}},links={{tab=3,title="Conquista"}}}
    end
    return {example(1,"O arquivo perdido","Aurora",true,false),example(1,"O arquivo perdido","Bruma",false,true),
        example(2,"Ao nascer do sol","Bruma",false,true),example(3,"Passos na névoa","Aurora",true,false)}
end
