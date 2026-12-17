local _,addon=...
local M,API=addon.Mounts,{}
addon.MountAPI=API
local store

function API.Characters()
    if not store or store.ReadOnly() then return {} end
    local list=store.Characters()
    for _,c in ipairs(list) do c.mounts=store.Mounts(c.guid) end
    return list
end

function API.Snapshot(now)
    local locks={}
    for i=1,GetNumSavedInstances() do
        local name,_,seconds,difficulty,locked,_,_,_,_,_,count,_,_,map=GetSavedInstanceInfo(i)
        if locked and seconds and seconds>0 then
            local l={name=name,map=map,difficulty=difficulty,reset=now+seconds,count=count or 0,dead={},bosses={}}
            for n=1,l.count do
                local boss,id,killed=GetSavedInstanceEncounterInfo(i,n)
                if killed then
                    l.dead[n]=true
                    if id then l.dead[id]=true end
                    l.bosses[n]=boss
                end
            end
            locks[#locks+1]=l
        end
    end
    return locks
end

local function handle(frame,event,boss,encounterName,difficultyID,groupSize,success)
    if event=="PLAYER_ENTERING_WORLD" then RequestRaidInfo(); return end
    local me=addon.AccountInventoryAPI.Me()
    local data=me and store.Mounts(me.guid)
    if not data then return end
    local now=GetServerTime()
    if event=="ENCOUNTER_END" or event=="BOSS_KILL" then
        if event=="ENCOUNTER_END" and ((issecretvalue and issecretvalue(success)) or success~=1) then return end
        if issecretvalue and issecretvalue(boss) then return end
        local _,_,difficulty=GetInstanceInfo()
        local seconds
        if difficulty==2 then seconds=GetQuestResetTime()
        else seconds=C_DateAndTime.GetSecondsUntilWeeklyReset() end
        if seconds and seconds>0 then M.Kill(data,boss,difficulty,now,now+seconds) end
    elseif event=="UPDATE_INSTANCE_INFO" then
        data.locks=API.Snapshot(now)
    end
    addon.CollectionsUI.Reload()
end

function API.Initialize(inventory)
    store=inventory
    if not rawget(_G,'C_MountJournal') or not CreateFrame then return end
    local f=CreateFrame("Frame")
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","UPDATE_INSTANCE_INFO","BOSS_KILL","ENCOUNTER_END","NEW_MOUNT_ADDED"}) do
        f:RegisterEvent(event)
    end
    f:SetScript("OnEvent",function(...)
        local ok,err=addon.DiagnosticAPI.Try(handle,...)
        if not ok then addon.DiagnosticAPI.Record("interface","mount_data_failed",err,{stage="mounts"}) end
    end)
end

function API.Fixture()
    local data={locks={}}
    M.Track(data,183)
    data.tracks[183].attempts=12
    local j={
        GetMountInfoByID=function(id)
            if id==183 then return "Cinzas de Al'ar",40192,134468,false,false,1,false,false,nil,false,false end
            if id==213 then return "Falcostruz Branco Veloz",46628,132250,false,false,1,false,false,nil,false,false end
            return "Grifo dourado",32235,294467,false,true,3,false,false,nil,false,true
        end,
        GetMountInfoExtraByID=function(id) return nil,nil,id==100 and "Vendedor" or "Kael'thas Andassol" end
    }
    return {now=100,chars={{name="Aurora",mounts=data},{name="Bruma",mounts={locks={},kills={[183]=500}}}},
        rows={M.Read(j,183),M.Read(j,213),M.Read(j,100)}}
end
