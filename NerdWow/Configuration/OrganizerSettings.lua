local _,addon=...
local O=addon.BankOrganizer
local Owner={}
addon.OrganizerSettings=Owner

local LEGACY={"orgGroups","orgCats","orgOrder","orgTabs","orgGuildModes"}
function Owner.LegacyValues(source,destination)
    if type(source)~="table" then return destination end
    for _,key in ipairs(LEGACY) do
        if type(source[key])=="string" then destination[key]=source[key] end
    end
    return destination
end

local function keys(map)
    local out={}
    for key in pairs(type(map)=="table" and map or {}) do
        if type(key)=="string" then out[#out+1]=key end
    end
    table.sort(out)
    return out
end

local function positive(value)
    return type(value)=="number" and value>0 and value<math.huge and value or 0
end

local function checkLimit(ok)
    if not ok then error("organizer_migration_limit",0) end
end

local function sources(root)
    local list,flat={},Owner.LegacyValues(root,{})
    for _,name in ipairs(keys(root.profiles)) do
        local profile=root.profiles[name]
        if type(profile)=="table" and type(profile.values)=="table" then
            local match=true
            for _,key in ipairs(LEGACY) do
                if (profile.values[key] or "")~=(flat[key] or "") then match=false; break end
            end
            list[#list+1]={name=name,values=profile.values,active=match,
                recent=math.max(positive(profile.orgUpdatedAt),positive(profile.updatedAt),positive(profile.lastUsedAt)),
                uses=positive(profile.orgUses)}
        end
    end
    table.sort(list,function(a,b)
        if a.recent~=b.recent then return a.recent>b.recent end
        if a.uses~=b.uses then return a.uses>b.uses end
        if a.active~=b.active then return a.active end
        return a.name<b.name
    end)
    list[#list+1]={values=flat}
    return list
end

local function mergeIDs(to,from,limit)
    local seen={}
    for _,id in ipairs(to) do seen[id]=true end
    for _,id in ipairs(from) do
        if not seen[id] then
            checkLimit(#to<limit)
            to[#to+1]=id
            seen[id]=true
        end
    end
end

local function mergeEdits(to,from)
    local seen={}
    for _,id in ipairs(to.plus) do seen[id]=true end
    for _,id in ipairs(to.minus) do seen[id]=true end
    for _,side in ipairs({"minus","plus"}) do
        for _,id in ipairs(from[side]) do
            if not seen[id] then
                checkLimit(#to[side]<O.MAX_IDS)
                to[side][#to[side]+1]=id
                seen[id]=true
            end
        end
    end
end

local function mergeDrawing(to,from)
    local seen,position={},#to
    for _,id in ipairs(to) do if id~=0 then seen[id]=true end end
    for index,id in ipairs(from) do
        if id~=0 and not seen[id] then
            position=math.max(position+1,index)
            checkLimit(position<=O.MAX_ORDER_IDS)
            for slot=#to+1,position-1 do to[slot]=0 end
            to[position]=id
            seen[id]=true
        end
    end
end

local function newData()
    return {version=1,characters={},warband="",guilds={},own={},categories="",order=""}
end

local function validLegacy(values,key)
    local value=values[key]
    return addon.Settings.Validate(key,value) and value or ""
end

local function migrate(root)
    local data,model=newData(),O.EmptyModel()
    local tabs,modes,drawings,byID,byOrigin,byDefinition={},{},{},{},{},{}
    local tabSource={}
    local profileByCharacter=type(root.profileByCharacter)=="table" and root.profileByCharacter or {}
    local conflicts,tabConflicts,modeConflicts=0,{},{}
    for _,source in ipairs(sources(root)) do
        local v=source.values
        local edits=O.ModelFromSettings(validLegacy(v,"orgCats"),validLegacy(v,"orgGroups"))
        local rules=O.DecodeTabs(validLegacy(v,"orgTabs"))
        local legacyModes,marked=O.DecodeGuildModes(validLegacy(v,"orgGuildModes"))
        if not marked then legacyModes=O.MigrateGuildModes(rules,legacyModes) end
        local remap,pendingModes={},{}
        for _,cat in ipairs(edits.custom) do
            local oldID=cat.id
            local origin=oldID.."\t"..cat.name:lower()
            cat.id="c1"
            local definition=O.EncodeModel({custom={cat}})
            cat.id=oldID
            local existing=byOrigin[origin] or byDefinition[definition]
            if existing then
                mergeEdits(existing,cat)
                mergeIDs(existing.include,cat.include,#O.CATEGORIES)
                remap[oldID]=existing.id
            else
                if byID[cat.id] then
                    local serial=1
                    while byID["migrada"..serial] do serial=serial+1 end
                    cat.id="migrada"..serial
                end
                checkLimit(#model.custom<O.MAX_CUSTOM)
                model.custom[#model.custom+1]=cat
                byID[cat.id],byDefinition[definition],remap[oldID]=cat,cat,cat.id
            end
            byOrigin[origin]=existing or cat
        end
        for id,edit in pairs(edits.edits) do
            if model.edits[id] then mergeEdits(model.edits[id],edit) else model.edits[id]=edit end
        end
        mergeIDs(model.keep,edits.keep,O.MAX_IDS)
        for id,value in pairs(edits.order) do model.order[remap[id] or id]=value end
        local order=O.DecodeOrder(validLegacy(v,"orgOrder"))
        for _,id in ipairs(keys(order)) do
            local target=remap[id] or id
            if drawings[target] then mergeDrawing(drawings[target],order[id]) else drawings[target]=order[id] end
        end
        for _,rule in ipairs(rules) do
            local kind,bank=O.ParseTabKey(rule.key)
            if kind=="guild" then pendingModes[bank]=legacyModes[bank] or "nao" end
            for index,id in ipairs(rule.accept) do rule.accept[index]=remap[id] or id end
            local previous=tabs[rule.key]
            if previous and not tabConflicts[rule.key] and O.EncodeTabs({previous})~=O.EncodeTabs({rule}) then
                tabConflicts[rule.key]=true; conflicts=conflicts+1
            end
            local chosen=tabSource[rule.key]
            local mapped=profileByCharacter[bank]
            if not previous or (kind=="bank" and chosen.recent==source.recent and chosen.uses==source.uses
                and mapped~=nil and mapped==source.name and mapped~=chosen.name) then
                tabs[rule.key],tabSource[rule.key]=rule,source
            end
        end
        for guild,mode in pairs(legacyModes) do pendingModes[guild]=mode end
        for guild,mode in pairs(pendingModes) do
            if not modes[guild] then modes[guild]=mode
            elseif modes[guild]~=mode and not modeConflicts[guild] then
                modeConflicts[guild]=true; conflicts=conflicts+1
            end
        end
    end
    local bankTabs,warband,guildTabs={},{},{}
    for _,key in ipairs(keys(tabs)) do
        local kind,bank=O.ParseTabKey(key)
        local list=warband
        if kind~="warband" then
            local destination=kind=="bank" and bankTabs or guildTabs
            destination[bank]=destination[bank] or {}
            list=destination[bank]
        end
        list[#list+1]=tabs[key]
        checkLimit(#list<=O.MAX_TABS)
    end
    for guid,list in pairs(bankTabs) do data.characters[guid]=O.EncodeTabs(list) end
    for guild,mode in pairs(modes) do data.guilds[guild]={tabs=O.EncodeTabs(guildTabs[guild]),mode=mode} end
    checkLimit(#keys(drawings)<=O.MAX_ORDER_CATS)
    data.warband,data.categories,data.order=O.EncodeTabs(warband),O.EncodeModel(model),O.EncodeOrder(drawings)
    return data,conflicts
end

function Owner.Open(root,settings)
    local data,conflicts=root.organizer,nil
    if data==nil then
        data,conflicts=migrate(root)
        root.organizer=data
    end
    if type(data)~="table" or data.version~=1 or type(data.characters)~="table"
        or type(data.guilds)~="table" or type(data.own)~="table" then return nil,"organizer_schema" end
    local h={}
    local function own(guid,guild)
        local byGuild=guid and data.own[guid]
        local result=type(byGuild)=="table" and byGuild[guild]
        return type(result)=="table" and result or nil
    end
    local function effective(guid,guild)
        local personal=own(guid,guild)
        if personal and personal.active==true then return personal end
        local shared=data.guilds[guild]
        return type(shared)=="table" and shared or nil
    end
    function h.Model() return O.DecodeModel(data.categories) end
    function h.Order() return O.DecodeOrder(data.order) end
    function h.CategoryKey() return data.categories,data.order end
    function h.SetModel(value)
        data.categories=O.EncodeModel(value); settings.Emit({"orgCats"}); return true
    end
    function h.SetOrder(value)
        data.order=O.EncodeOrder(value); settings.Emit({"orgOrder"}); return true
    end
    function h.PageTargets() return O.DecodePageTargets(data.pageTargets) end
    function h.DrawingMigrated(id) return data.pagesMigrated and data.pagesMigrated[id]==1 end
    function h.SaveDrawing(id,order,targets,migration)
        local all=h.Order(); all[id]=order
        local encoded=O.EncodeOrder(all)
        local decoded=O.DecodeOrder(encoded)[id] or {}
        if #decoded~=#(order or {}) then return false end
        local pages=h.PageTargets(); pages[id]=targets
        data.order,data.pageTargets=encoded,O.EncodePageTargets(pages)
        data.pagesMigrated=data.pagesMigrated or {}; data.pagesMigrated[id]=1
        if not migration then settings.Emit({"orgOrder"}) end; return true
    end
    function h.Rules(guid,guild)
        local scope=effective(guid,guild)
        local list=O.DecodeTabs(data.characters[guid])
        for _,rule in ipairs(O.DecodeTabs(data.warband)) do list[#list+1]=rule end
        for _,rule in ipairs(O.DecodeTabs(scope and scope.tabs)) do list[#list+1]=rule end
        return list
    end
    function h.SetRule(guid,guild,key,rule)
        local kind,bank=O.ParseTabKey(key)
        local target,field
        if kind=="bank" and bank==guid then target,field=data.characters,guid
        elseif kind=="warband" then target,field=data,"warband"
        elseif kind=="guild" and bank==guild then
            target=effective(guid,guild)
            if not target then target={}; data.guilds[guild]=target end
            field="tabs"
        else return nil,"organizer_scope" end
        target[field]=O.EncodeTabs(O.SetTabRule(O.DecodeTabs(target[field]),key,rule))
        settings.Emit({"orgTabs"}); return true
    end
    function h.GuildMode(guid,guild)
        local scope=effective(guid,guild)
        return scope and O.GuildMode({[guild]=scope.mode},guild) or "nao"
    end
    function h.SetGuildMode(guid,guild,mode)
        if type(guild)~="string" or guild=="" then return nil,"organizer_scope" end
        if O.GuildMode({[guild]=mode},guild)~=mode then return nil,"invalid_setting" end
        local scope=effective(guid,guild)
        if not scope then scope={}; data.guilds[guild]=scope end
        scope.mode=mode
        settings.Emit({"orgGuildModes"}); return true
    end
    function h.GuildOwn(guid,guild)
        local scope=own(guid,guild)
        return scope~=nil and scope.active==true
    end
    function h.SetGuildOwn(guid,guild,active)
        if not guid or not guild then return nil,"organizer_scope" end
        local scope=own(guid,guild)
        if not scope and not active then return true end
        if not scope then
            if type(data.own[guid])~="table" then data.own[guid]={} end
            scope={tabs="",mode="nao"}
            data.own[guid][guild]=scope
        end
        scope.active=active
        settings.Emit({"orgTabs","orgGuildModes","orgGuildScope"}); return true
    end
    function h.CanCopyGuild(guid,guild)
        local scope=own(guid,guild)
        local shared=data.guilds[guild]
        return scope~=nil and scope.active==true and scope.tabs=="" and scope.mode=="nao"
            and type(shared)=="table" and ((shared.tabs or "")~="" or (shared.mode or "nao")~="nao")
    end
    function h.CopyGuild(guid,guild)
        if not h.CanCopyGuild(guid,guild) then return nil,"organizer_scope" end
        local scope,shared=own(guid,guild),data.guilds[guild]
        scope.tabs,scope.mode=shared.tabs or "",shared.mode or "nao"
        settings.Emit({"orgTabs","orgGuildModes","orgGuildScope"}); return true
    end
    return h,nil,conflicts
end
