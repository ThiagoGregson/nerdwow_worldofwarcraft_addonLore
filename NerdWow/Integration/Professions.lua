local _,addon=...
local P,Acc=addon.Professions,addon.AccountInventory
local API={BATCH=80}
addon.ProfessionsAPI=API
local st={revision=0, listeners={}, scanned={}, open=false}
local function G(n) return rawget(_G,n) end
local function combat() local f=G("InCombatLockdown"); return f and f()==true end
local function safe(fn,stage,...)
    local ok,a,b=addon.DiagnosticAPI.Try(fn,...)
    if not ok then addon.DiagnosticAPI.Record("interface","professions_failed",a,{stage=stage}); return nil end
    return a,b
end
local function after(delay,fn)
    local timer=G("C_Timer")
    if timer and timer.After then timer.After(delay,fn) else fn() end
end
local function me()
    local a=addon.AccountInventoryAPI
    local c=a and a.Me()
    return c and c.guid
end
local function notify(reason)
    for _,fn in pairs(st.listeners) do safe(fn,"notify",reason) end
end
local function invalidate(changed)
    st.revision=st.revision+1
    st.model=nil
    if changed then st.snapshot=nil; st.count=nil end
    notify("invalidated")
end
local function snapshot()
    if not st.snapshot then
        st.snapshot=st.store and st.store.ProfessionData() or {characters={},cache={}}
        st.count=0
        for _,c in ipairs(st.snapshot.characters) do
            for _,g in pairs(c.groups) do for _ in pairs(P.DecodeIDs(g.recipes)) do st.count=st.count+1 end end
        end
    end
    return st.snapshot
end
function API.Count() snapshot(); return st.count or 0 end
function API.Bytes() return P.Bytes(snapshot()) end
function API.Listen(key,fn) st.listeners[key]=fn end
local function itemInfo(id)
    local a=addon.AccountInventoryAPI
    return a and a.Info(tostring(id))
end
local function recipeInfo(id)
    local C=G("C_Spell")
    local name=C and C.GetSpellName and C.GetSpellName(id)
    local icon=C and C.GetSpellTexture and C.GetSpellTexture(id)
    return {name=name,icon=icon}
end
local function skillInfo(id,base)
    local T=G("C_TradeSkillUI")
    if not T or not T.GetProfessionInfoBySkillLineID then return {} end
    local info=T.GetProfessionInfoBySkillLineID(id)
    if type(info)~="table" then
        local name=T.GetTradeSkillDisplayName and T.GetTradeSkillDisplayName(id)
        return {name=name}
    end
    return {name=info.parentProfessionName or info.professionName,expansion=info.expansionName}
end
function API.Overview()
    local snapshot=st.store and st.store.ProfessionData(true) or {characters={}}
    return P.Overview(snapshot,me(),function(id,base)
        local ok,data=pcall(skillInfo,id,base)
        if not ok then return {} end
        local expansion=data.expansion
        if id~=base and (not expansion or expansion=="" or expansion==UNKNOWN or expansion=="Unknown") then
            local api=G("C_TradeSkillUI")
            local read,label=pcall(api and api.GetTradeSkillDisplayName,id)
            data.expansion=read and type(label)=="string" and label~="" and label~=UNKNOWN and label~="Unknown" and label or nil
        end
        return data
    end)
end
local function finishBuild(thread,revision)
    if revision~=st.revision then
        st.building=nil
        notify("invalidated")
        return
    end
    local ok,value=coroutine.resume(thread)
    if not ok then
        st.building=nil
        addon.DiagnosticAPI.Record("interface","professions_calculation_failed",{message=tostring(value)},{stage="model"})
        st.failedRevision=revision; notify("failed"); return
    end
    if coroutine.status(thread)=="dead" then
        st.building=nil; st.model=value; notify("model")
    else addon.Performance.Timer("Professions.After",after,0,function() finishBuild(thread,revision) end) end
end
function API.Model()
    if st.model then return st.model end
    if st.building or st.failedRevision==st.revision then return nil end
    local data=snapshot()
    if API.Count()==0 then
        st.model=P.Build(data,{},itemInfo,recipeInfo,skillInfo)
        return st.model
    end
    local revision=st.revision
    local thread=coroutine.create(function()
        local holdings,n={},0
        local function yield()
            n=n+1
            if n%API.BATCH==0 then coroutine.yield() end
        end
        if st.store then st.store.Each(function(h) holdings[#holdings+1]=h end,yield) end
        return P.Build(data,holdings,itemInfo,recipeInfo,skillInfo,yield)
    end)
    st.building=true
    addon.Performance.Timer("Professions.After2",after,0,function() finishBuild(thread,revision) end)
    return st.model
end
local GATHERING={[182]=true,[186]=true,[393]=true}
local function captureMetadata()
    local get,prof=G("GetProfessions"),G("GetProfessionInfo")
    local guid=me()
    if not guid or not st.store or not get or not prof then return end
    local ids={get()}
    local metadata={}
    for i=1,5 do
        if ids[i] then
            local _,icon,rank,max,_,_,id=prof(ids[i])
            if not P.ID(id) or type(rank)~="number" or type(max)~="number" then return end
            metadata[id]={base=id,rank=rank,max=max,kind=i>2 and 3 or GATHERING[id] and 2 or 1,icon=icon}
        end
    end
    local T=G("C_TradeSkillUI")
    if T and T.GetAllProfessionTradeSkillLines and T.GetProfessionInfoBySkillLineID then
        for _,id in ipairs(safe(T.GetAllProfessionTradeSkillLines,"skill_lines") or {}) do
            if P.ID(id) then
                local skill=safe(T.GetProfessionInfoBySkillLineID,"skill_info",id)
                local base=skill and metadata[skill.parentProfessionID]
                if base and type(skill.skillLevel)=="number" and skill.skillLevel>0 and type(skill.maxSkillLevel)=="number" then
                    metadata[id]={base=skill.parentProfessionID,rank=skill.skillLevel,max=skill.maxSkillLevel,kind=base.kind,icon=base.icon}
                end
            end
        end
    end
    st.metadata=metadata
    local clock=G("GetServerTime")
    local ok,changed=st.store.SetProfessionMetadata(guid,metadata,true,clock and clock())
    st.pendingMetadata=not ok
    if changed then invalidate(true) end
end
local function captureTracked()
    local T=G("C_TradeSkillUI")
    local guid=me()
    if not guid or not st.store or not T or not T.GetRecipesTracked then return end
    local list=T.GetRecipesTracked(false)
    if type(list)~="table" then return end
    local ids={}
    for _,id in ipairs(list) do if P.ID(id) then ids[id]=true end end
    local encoded=P.EncodeIDs(ids)
    if encoded and st.store.SetProfessionTracked(guid,encoded) then invalidate(true) end
end
local function ownWindow(T)
    if not st.open or combat() or not T or not T.GetBaseProfessionInfo or not T.GetAllRecipeIDs
        or not T.IsTradeSkillLinked or not T.IsTradeSkillGuild then return false end
    return not T.IsTradeSkillLinked() and not T.IsTradeSkillGuild()
        and not (T.IsNPCCrafting and T.IsNPCCrafting()) and not (T.IsDataSourceChanging and T.IsDataSourceChanging())
end
local function schematic(T,id,recipe)
    local data=T.GetRecipeSchematic(id,false)
    if type(data)~="table" or type(data.reagentSlotSchematics)~="table" then return end
    local d={output=data.outputItemID or (recipe.qualityItemIDs and recipe.qualityItemIDs[1]),icon=data.icon or recipe.icon,source=recipe.sourceType,slots={},
        incomplete=recipe.isGatheringRecipe or recipe.isSalvageRecipe or recipe.isRecraft}
    for _,slot in ipairs(data.reagentSlotSchematics) do
        if slot.required then
            local ids,valid={},true
            for _,r in ipairs(slot.reagents or {}) do
                if P.ID(r.itemID) then ids[#ids+1]=r.itemID else valid=false end
            end
            if not valid or #ids==0 or not P.ID(slot.quantityRequired) or #(slot.variableQuantities or {})>0 then
                d.incomplete=true
            else d.slots[#d.slots+1]={need=slot.quantityRequired,ids=ids} end
        end
    end
    return P.EncodeDescriptor(d)
end
local function collect()
    local T=G("C_TradeSkillUI")
    if not ownWindow(T) then return end
    local guid=me()
    local info=T.GetBaseProfessionInfo()
    local base=info and info.professionID
    local child=T.GetProfessionChildSkillLineID and T.GetProfessionChildSkillLineID() or 0
    local scanKey=tostring(base)..":"..tostring(child)
    if not (guid and P.ID(base) and st.metadata and st.metadata[base]) or st.scanned[scanKey] or st.scan then return end
    if not T.GetRecipeInfo or not T.GetRecipeSchematic or not T.GetProfessionInfoByRecipeID then return end
    local ids=T.GetAllRecipeIDs()
    if type(ids)~="table" or #ids==0 then return end
    local token={}
    st.scan=token
    local groups,cache,lists={}, {},{}
    local index,complete=1,true
    local function step()
        if st.scan~=token then return end
        local current=ownWindow(T) and T.GetBaseProfessionInfo()
        if not current or current.professionID~=base or me()~=guid or (T.GetProfessionChildSkillLineID and T.GetProfessionChildSkillLineID()~=child) then st.scan=nil; return end
        for i=index,math.min(index+API.BATCH-1,#ids) do
            local id=ids[i]
            local recipe=P.ID(id) and T.GetRecipeInfo(id)
            if not recipe then complete=false
            elseif not recipe.isDummyRecipe and not recipe.isRecraft then
                local skill=T.GetProfessionInfoByRecipeID(id)
                local groupID=skill and skill.professionID
                if not P.ID(groupID) or type(skill.skillLevel)~="number" or type(skill.maxSkillLevel)~="number"
                    or (skill.parentProfessionID and skill.parentProfessionID~=base and groupID~=base) then
                    complete=false
                else
                    local g=groups[groupID]
                    if not g then
                        g={base=base,rank=skill.skillLevel or 0,max=skill.maxSkillLevel or 0,kind=st.metadata[base].kind,icon=st.metadata[base].icon}
                        groups[groupID]=g; lists[groupID]={}
                    end
                    if type(recipe.learned)~="boolean" then complete=false
                    else lists[groupID][id]=recipe.learned end
                    local encoded=schematic(T,id,recipe)
                    if encoded then cache[id]=encoded end
                end
            end
        end
        index=index+API.BATCH
        if index<=#ids then addon.Performance.Timer("Professions.After3",after,0,function()
            if st.scan~=token then return end
            local ok,fault=addon.DiagnosticAPI.Try(step)
            if not ok then st.scan=nil; addon.DiagnosticAPI.Record("interface","professions_failed",fault,{stage="scan_batch"}) end
        end); return end
        st.scan=nil
        if not complete then
            addon.DiagnosticAPI.Record("interface","professions_partial",{message="lista incompleta"},{stage="recipe_list"})
            return
        end
        for id,list in pairs(lists) do
            groups[id].recipes=P.EncodeIDs(list)
            if not groups[id].recipes then
                addon.DiagnosticAPI.Record("interface","professions_limit",{message="lista acima do limite"},{stage="recipe_list"})
                return
            end
        end
        local ok,_,capped=st.store.RecordProfession(guid,base,groups,cache)
        if ok then
            st.scanned[scanKey]=true
            invalidate(true)
        end
        if capped then addon.DiagnosticAPI.Record("interface","professions_limit",{message="limite do registro de receitas"},{stage="recipe_cache"}) end
        captureTracked()
    end
    local function runStep()
        local ok,fault=addon.DiagnosticAPI.Try(step)
        if not ok then st.scan=nil; addon.DiagnosticAPI.Record("interface","professions_failed",fault,{stage="scan_batch"}) end
    end
    runStep()
end
local function queue()
    if st.queued then return end
    st.queued=true
    addon.Performance.Timer("Professions.After4",after,.25,function() st.queued=nil; safe(collect,"recipe_list") end)
end
function API.Track(row)
    local T=G("C_TradeSkillUI")
    if combat() or not row or row.guid~=me() or not T or not T.SetRecipeTracked then return false end
    local ok,fault=addon.DiagnosticAPI.Try(T.SetRecipeTracked,row.id,not row.tracked,false)
    if not ok then addon.DiagnosticAPI.Record("interface","professions_failed",fault,{stage="track"}); return false end
    safe(captureTracked,"tracked")
    return true
end
function API.OpenReason(group)
    local T=G("C_TradeSkillUI")
    if not group then return "selecione uma profissão" end
    if group.guid~=me() then return "abra com o personagem da profissão" end
    if combat() then return "fora de combate" end
    if not T or not T.OpenTradeSkill then return "abertura indisponível no cliente" end
end
function API.CanOpen(group) return API.OpenReason(group)==nil end
function API.Open(group)
    if not API.CanOpen(group) then return false end
    local T=G("C_TradeSkillUI")
    local ok=safe(T.OpenTradeSkill,"open",group.id)
    if not ok and group.base~=group.id then ok=safe(T.OpenTradeSkill,"open_base",group.base) end
    return ok==true
end
function API.Details(row)
    local T=G("C_TradeSkillUI")
    if not row or row.guid~=me() or not T then return {} end
    local requirements={}
    if T.GetRecipeRequirements then
        for _,req in ipairs(safe(T.GetRecipeRequirements,"requirements",row.id) or {}) do
            if type(req.name)=="string" then requirements[#requirements+1]=req.name end
        end
    end
    local source=T.GetRecipeSourceText and safe(T.GetRecipeSourceText,"source",row.id)
    return {tools=table.concat(requirements,", "),source=type(source)=="string" and source or nil}
end
function API.Initialize(store)
    st.store=store
    local inv=addon.AccountInventoryAPI
    if inv then inv.Listen("professions",function(changed)
        if changed~=false then
            if st.pendingMetadata then safe(captureMetadata,"skills"); safe(captureTracked,"tracked") end
            local chars=st.store and st.store.Characters() or {}
            local known=st.snapshot and st.snapshot.characters
            if known and #chars~=#known then st.snapshot=nil; st.count=nil end
            invalidate(false)
        end
    end) end
    if not G("CreateFrame") or not G("GetProfessions") then return end
    local f=CreateFrame("Frame")
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","SKILL_LINES_CHANGED","TRADE_SKILL_SHOW","TRADE_SKILL_CLOSE",
        "TRADE_SKILL_LIST_UPDATE","NEW_RECIPE_LEARNED","TRACKED_RECIPE_UPDATE","PLAYER_REGEN_ENABLED"}) do
        safe(function() f:RegisterEvent(event) end,"register_"..event)
    end
    f:SetScript("OnEvent",addon.Performance.Wrap("Professions.OnEvent",function(_,event)
        if event=="PLAYER_ENTERING_WORLD" or event=="SKILL_LINES_CHANGED" then
            safe(captureMetadata,"skills"); safe(captureTracked,"tracked")
        elseif event=="TRACKED_RECIPE_UPDATE" then safe(captureTracked,"tracked")
        elseif event=="TRADE_SKILL_CLOSE" then st.open=false; st.scan=nil; st.scanned={}
        elseif event=="TRADE_SKILL_SHOW" then
            st.open=true; st.scanned={}; safe(captureMetadata,"skills"); queue()
        elseif event=="NEW_RECIPE_LEARNED" then st.scanned={}; st.scan=nil; queue()
        elseif st.open then queue() end
    end))
end

