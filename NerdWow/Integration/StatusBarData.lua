local _,addon=...
local Data={}
addon.StatusBarData=Data
local S=addon.StatusBars

local function plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
local function read(fn,...)
    if type(fn)~="function" then return end
    local ok,a,b,c,d,e=pcall(fn,...)
    if ok then return plain(a),plain(b),plain(c),plain(d),plain(e) end
end
local function field(info,key,kind)
    local value=type(info)=="table" and plain(info[key])
    if type(value)==kind then return value end
end
local function num(info,key) return field(info,key,"number") end
local function str(info,key) return field(info,key,"string") end

function Data.XP()
    local level=read(UnitLevel,"player")
    local capped=GameRulesUtil and read(GameRulesUtil.IsPlayerAtEffectiveMaxLevel)
    local maximumLevel=GameRulesUtil and read(GameRulesUtil.GetEffectiveMaxLevelForPlayer)
    maximumLevel=maximumLevel or read(GetMaxLevelForPlayerExpansion)
    local disabled=read(IsXPUserDisabled)
    local trialCap=read(GameLimitedMode_IsBankedXPActive) and read(GameLimitedMode_GetLevelLimit)
    if type(level)=="number" and type(trialCap)=="number" and level>=trialCap then return end
    if disabled==true or capped==true or (type(level)=="number" and type(maximumLevel)=="number" and level>=maximumLevel) then return end
    local state,name,multiplier=read(GetRestState)
    return S.Experience(read(UnitXP,"player"),read(UnitXPMax,"player"),level,read(GetXPExhaustion),state,name,multiplier)
end

-- A tabela da Blizzard não fornece emblema genérico por factionID. O atlas do Renome e os ícones de amizade
-- são oficiais; o Kirin Tor é o emblema explicitamente identificado na referência da Tela 1.
local KIRIN_TOR=1090
function Data.Reputation()
    local r=C_Reputation
    if not r then return end
    local watched=read(r.GetWatchedFactionData)
    local id,name=num(watched,"factionID"),str(watched,"name")
    if not id or id<=0 or not name or name=="" then return end
    local out={id=id,name=name,reaction=num(watched,"reaction"),account=read(r.IsAccountWideReputation,id)==true}
    local major=C_MajorFactions and read(r.IsMajorFaction,id)==true
    local renown=major and read(C_MajorFactions.GetMajorFactionData,id)
    local maximumRenown=major and read(C_MajorFactions.HasMaximumRenown,id)==true
    local kit=str(renown,"textureKit")
    if kit and kit~="" then
        local atlas=("majorfactions_icons_%s512"):format(kit)
        if C_Texture and read(C_Texture.GetAtlasInfo,atlas) then out.atlas=atlas end
    end
    out.blue=major
    if (not major or maximumRenown) and read(r.IsFactionParagonForCurrentPlayer,id)==true then
        local value,threshold,_,pending,lowLevel=read(r.GetFactionParagonInfo,id)
        out.reward=pending==true and lowLevel~=true
        out.kind,out.absolute="paragon",value
        out.value,out.max=S.Paragon(value,threshold,out.reward)
        out.rank=num(renown,"renownLevel")
    elseif major then
        out.kind,out.rank="renown",num(renown,"renownLevel")
        out.capped=maximumRenown
        out.value,out.max=num(renown,"renownReputationEarned"),num(renown,"renownLevelThreshold")
        local base=out.rank and read(C_MajorFactions.GetTotalReputationForRenownLevel,id,out.rank)
        if type(base)=="number" and (out.value or out.capped) then out.absolute=base+(out.value or 0) end
    else
        local friend=C_GossipInfo and read(C_GossipInfo.GetFriendshipReputation,id)
        local friendID=num(friend,"friendshipFactionID")
        local low,high,total
        if friendID and friendID>0 then
            out.kind,out.standing,out.icon="friendship",str(friend,"reaction"),num(friend,"texture")
            low,high,total=num(friend,"reactionThreshold"),num(friend,"nextThreshold"),num(friend,"standing")
            out.capped=not high and total~=nil
        else
            out.kind,out.rank="standing",out.reaction
            low,high,total=num(watched,"currentReactionThreshold"),num(watched,"nextReactionThreshold"),num(watched,"currentStanding")
            out.capped=out.reaction~=nil and out.reaction==(MAX_REPUTATION_REACTION or 8)
            if id==KIRIN_TOR then out.icon="Interface\\Icons\\Achievement_Reputation_KirinTor" end
        end
        out.absolute=total
        if low and high and total then out.value,out.max=total-low,high-low end
    end
    return S.Reputation(out)
end

function Data.OpenReputation(id)
    local r=C_Reputation
    if not r or not addon.EconomyAPI.OpenNative("reputations") then return false end
    local function find()
        for index=1,read(r.GetNumFactions) or 0 do
            if num(read(r.GetFactionDataByIndex,index),"factionID")==id then return index end
        end
    end
    local index=find()
    -- O jogador pediu a facção pelo clique; cabeçalhos recolhidos precisam aparecer para o índice existir.
    if not index and r.ExpandAllFactionHeaders then r.ExpandAllFactionHeaders(); index=find() end
    if index and r.SetSelectedFaction then
        r.SetSelectedFaction(index)
        if EventRegistry then EventRegistry:TriggerEvent("ReputationFrame.NewFactionSelected") end
        local box=ReputationFrame and ReputationFrame.ScrollBox
        if box and box.ScrollToElementDataByPredicate then
            box:ScrollToElementDataByPredicate(function(row) return num(row,"factionID")==id end)
        end
    end
    return index~=nil
end
