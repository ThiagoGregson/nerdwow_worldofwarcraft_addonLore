local _, addon = ...
local Chat = { LIMIT = 250, Tabs = {"Geral", "Guilda", "Grupo", "Sussurros", "Comércio"} }
addon.Chat = Chat

-- Cada evento tem um único destino. Geral também recebe os canais restantes.
local routes = {
    SAY={1,"F"}, YELL={1,"Grit"}, EMOTE={1,"Em"}, TEXT_EMOTE={1,"Em"},
    CHANNEL={1,"C"}, GUILD={2,"Gu"}, OFFICER={2,"Of"},
    PARTY={3,"Gr"}, PARTY_LEADER={3,"Líder"}, RAID={3,"Ra"}, RAID_LEADER={3,"Líder"},
    RAID_WARNING={3,"Aviso"}, INSTANCE_CHAT={3,"Inst"}, INSTANCE_CHAT_LEADER={3,"Líder"},
    WHISPER={4,"De"}, WHISPER_INFORM={4,"Para"}, BN_WHISPER={4,"BN"}, BN_WHISPER_INFORM={4,"Para BN"},
}
Chat.Events = {}
for kind in pairs(routes) do Chat.Events[#Chat.Events+1] = "CHAT_MSG_"..kind end
table.sort(Chat.Events)

local fold = addon.Corners.Fold
local function plain(value)
    return (value:gsub("|H.-|h(.-)|h","%1"):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
end

function Chat.Route(event, zone, number)
    local kind = event:sub(10)
    local route = routes[kind]
    if not route then return end
    if kind == "CHANNEL" then
        if zone == 2 or zone == 42 then return 5, "Com", kind end
        return 1, number and number > 0 and tostring(number) or "C", kind
    end
    return route[1], route[2], kind
end

function Chat.New()
    local model = {tabs={}, active=1, query="", visible=false, bottom=true}
    for i in ipairs(Chat.Tabs) do model.tabs[i] = {rows={}, unread=0} end

    function model.Total()
        local total = 0
        for _, tab in ipairs(model.tabs) do total = total + tab.unread end
        return total
    end

    function model.Read()
        if model.visible and model.bottom and model.query == "" then
            model.tabs[model.active].unread = 0
        end
    end

    function model.Select(index, query)
        model.active, model.query, model.bottom = index, fold(query or ""), true
        model.Read()
    end

    function model.Matches(row)
        return model.query == "" or (row.key and row.key:find(model.query,1,true) ~= nil)
    end

    function model.Add(index, row, player)
        local tab = model.tabs[index]
        if row.protected then
            if tab.protected then return end
            tab.protected = true
        elseif not row.censored then
            local text = fold(plain(row.text))
            row.key = (row.battleNetToken and "" or fold(row.sender).." ")..text
            row.mention = not row.own and player and player ~= "" and (" "..text.." "):find(
                "[^%w\128-\255]"..player:gsub("(%W)","%%%1").."[^%w\128-\255]") ~= nil
        end
        local rows = tab.rows
        if #rows == Chat.LIMIT then
            local old = table.remove(rows,1)
            if old.protected then tab.protected = false end
        end
        rows[#rows+1] = row
        local current = model.visible and model.active == index
        if not row.own and (not current or not model.bottom or model.query ~= "") then
            tab.unread = math.min(Chat.LIMIT, tab.unread+1)
        end
        return current and model.Matches(row)
    end
    return model
end
