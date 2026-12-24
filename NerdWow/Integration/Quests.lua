local _, addon = ...
local API = {}
addon.QuestAPI = API
local reader = addon.DialogueAPI.Reader

local function objectives(r, questID)
    local raw = r.Table(r.Call(C_QuestLog.GetQuestObjectives, questID))
    if not raw or #raw > addon.QuestDialogue.MAX_ENTRIES then return nil end
    local result = {}
    for index = 1, #raw do
        local entry = r.Table(raw[index])
        if entry then
            result[#result + 1] = { index = index, text = r.String(entry.text), kind = r.String(entry.type),
                fulfilled = r.Number(entry.numFulfilled, 0), required = r.Number(entry.numRequired, 0),
                finished = r.Boolean(entry.finished) }
        end
    end
    return result
end

local function items(r, kind, countFunction)
    local count = r.Number(r.Call(countFunction), 0, addon.QuestDialogue.MAX_ENTRIES)
    if count == nil then return nil end
    local result = {}
    for index = 1, count do
        local hidden = kind == "required" and r.Boolean(r.Call(IsQuestItemHidden, index))
        if not hidden then
            local name, icon, quantity, quality, _, itemID = r.Call(GetQuestItemInfo, kind, index)
            itemID = r.Number(itemID, 1)
            if not itemID then
                local link = r.String(r.Call(GetQuestItemLink, kind, index))
                if link then itemID = r.Number(tonumber(link:match("item:(%d+)")), 1) end
            end
            local texture = r.Number(icon, 1) or r.String(icon)
            if texture == "" then texture = nil end
            result[#result + 1] = { index = index, itemID = itemID, name = r.String(name),
                icon = texture, quantity = r.Number(quantity, 0), quality = r.Number(quality, 0, 8) }
        end
    end
    return result
end

-- Fonte confiável para missão iniciada por item: o próprio item na bolsa informa a
-- missão que inicia. Varredura limitada às bolsas equipadas do personagem.
local function itemQuest(r, itemID)
    local bags = type(C_Container) == "table" and C_Container
    if not bags or type(bags.GetContainerNumSlots) ~= "function" or type(bags.GetContainerItemID) ~= "function"
        or type(bags.GetContainerItemQuestInfo) ~= "function" then return nil end
    local last = r.Number(NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS, 0, 16) or 4
    for bag = 0, last do
        local slots = r.Number(r.Call(bags.GetContainerNumSlots, bag), 0, addon.QuestDialogue.MAX_ENTRIES) or 0
        for slot = 1, slots do
            if r.Number(r.Call(bags.GetContainerItemID, bag, slot), 1) == itemID then
                local info = r.Table(r.Call(bags.GetContainerItemQuestInfo, bag, slot))
                local questID = info and r.Number(info.questID, 1)
                if questID then return questID end
            end
        end
    end
end

function API.Location()
    local value = addon.Wow.ReadLocation()
    return value
end

-- Na oferta, GetQuestID pode vir vazio (ex.: missão de item ainda não exposta). Então
-- devolve a leitura sem quest.id; a captura decide nova tentativa ou registro degradado.
function API.Read(moment, startItemID)
    local r = reader()
    startItemID = moment == "OFFER" and r.Number(startItemID, 1) or nil
    local questID = r.Number(r.Call(GetQuestID), 1)
    -- ID secreto ou erro de API continua falha; só a ausência real (nil/0) segue degradada.
    local restricted = r.Issue()
    if not questID and not restricted and startItemID then questID = itemQuest(r, startItemID) end
    if not questID and (moment ~= "OFFER" or restricted) then
        local code, detail = r.Issue(); return nil, code or "api_unavailable", detail
    end
    local result = { moment = moment, quest = { id = questID, title = r.String(r.Call(GetTitleText)) },
        npc = addon.DialogueAPI.ReadNPC(r, startItemID), location = API.Location(), startItemID = startItemID }
    if moment ~= "COMPLETE" and questID then result.objectives = objectives(r, questID) end
    if moment == "OFFER" then
        result.quest.description = r.String(r.Call(GetQuestText))
        result.quest.objectiveText = r.String(r.Call(GetObjectiveText))
    elseif moment == "PROGRESS" then
        result.quest.progressText = r.String(r.Call(GetProgressText))
        local hidden = type(C_QuestOffer) == "table" and r.Boolean(r.Call(C_QuestOffer.GetHideRequiredItems))
        if not hidden then result.requiredItems = items(r, "required", GetNumQuestItems) end
    elseif moment == "COMPLETE" then
        result.quest.rewardText = r.String(r.Call(GetRewardText))
    end
    if moment == "OFFER" or moment == "COMPLETE" then
        result.rewards = { choices = items(r, "choice", GetNumQuestChoices),
            fixed = items(r, "reward", GetNumQuestRewards),
            money = r.Number(r.Call(GetRewardMoney), 0), experience = r.Number(r.Call(GetRewardXP), 0) }
        if not result.rewards.choices and not result.rewards.fixed
            and result.rewards.money == nil and result.rewards.experience == nil then result.rewards = nil end
    end
    return result, r.Issue()
end

function API.ReadLog(questID, moment)
    local r = reader()
    questID = r.Number(questID, 1)
    if not questID then local code, detail = r.Issue(); return nil, code or "api_unavailable", detail end
    local result = { moment = moment, quest = { id = questID,
        title = r.String(r.Call(C_QuestLog.GetTitleForQuestID, questID)) } }
    if moment ~= "COMPLETE" then result.objectives = objectives(r, questID) end
    return result, r.Issue()
end

function API.EventInfo(questID, experience, money)
    local r = reader()
    questID = r.Number(questID, 1)
    if not questID then local code, detail = r.Issue(); return nil, code or "api_unavailable", detail end
    return { questID = questID, experience = r.Number(experience, 0), money = r.Number(money, 0) }, r.Issue()
end

function API.ObserveSelection(callback)
    if type(hooksecurefunc) ~= "function" or type(GetQuestReward) ~= "function" then return false end
    local ok = pcall(hooksecurefunc, "GetQuestReward", addon.Performance.Wrap("Quests.hook.GetQuestReward",function(index)
        local r = reader()
        index = r.Number(index, 1, addon.QuestDialogue.MAX_ENTRIES)
        local questID = r.Number(r.Call(GetQuestID), 1)
        -- Uma tentativa restrita/ambígua também invalida a escolha observada antes.
        callback(questID, index)
    end))
    if not ok then return nil, "api_error" end
    return true
end
