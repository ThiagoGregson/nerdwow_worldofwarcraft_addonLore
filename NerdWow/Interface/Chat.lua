local _, addon = ...
local Chat = { LIMIT = 250, Tabs = {"Geral", "Guilda", "Grupo", "Sussurros", "Comércio", "Sistema"} }
addon.Chat = Chat

-- Cada evento tem um único destino. Geral também recebe os canais restantes.
local routes = {
    SAY={1,"F"}, YELL={1,"Grit"}, EMOTE={1,"Em"}, TEXT_EMOTE={1,"Em"},
    CHANNEL={1,"C"}, GUILD={2,"Gu"}, OFFICER={2,"Of"},
    PARTY={3,"Gr"}, PARTY_LEADER={3,"Líder"}, RAID={3,"Ra"}, RAID_LEADER={3,"Líder"},
    RAID_WARNING={3,"Aviso"}, INSTANCE_CHAT={3,"Inst"}, INSTANCE_CHAT_LEADER={3,"Líder"},
    WHISPER={4,"De"}, WHISPER_INFORM={4,"Para"}, BN_WHISPER={4,"BN"}, BN_WHISPER_INFORM={4,"Para BN"},
}
-- Sexta aba: mensagens do jogo, cada uma com o seu tipo (Interface/ChatSystem.lua).
local System=addon.ChatSystem
for kind,entry in pairs(System.Routes) do routes[kind]={System.TAB,entry} end
Chat.Events = {}
for kind in pairs(routes) do Chat.Events[#Chat.Events+1] = "CHAT_MSG_"..kind end
table.sort(Chat.Events)

local fold = addon.Corners.Fold
local plain = System.Plain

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


Chat.LIMIT_BYTES = 255
Chat.Commands = {
    s="SAY", dizer="SAY", y="YELL", gritar="YELL", p="PARTY", grupo="PARTY",
    g="GUILD", guilda="GUILD", o="OFFICER", oficial="OFFICER", ra="RAID", raide="RAID",
    i="INSTANCE_CHAT", rw="RAID_WARNING", e="EMOTE", me="EMOTE",
}
Chat.Names = {SAY="Dizer",YELL="Gritar",PARTY="Grupo",RAID="Raide",INSTANCE_CHAT="Instância",
    GUILD="Guilda",OFFICER="Oficial",EMOTE="Emote",RAID_WARNING="Aviso",WHISPER="Sussurro"}

local fullChannels={PARTY_LEADER="Líder do grupo",RAID_LEADER="Líder da raide",
    INSTANCE_CHAT_LEADER="Líder da instância",WHISPER_INFORM="Para",BN_WHISPER="Battle.net",
    BN_WHISPER_INFORM="Para Battle.net",TEXT_EMOTE="Emote"}
function Chat.ChannelName(row)
    return row.fullChannel or fullChannels[row.kind] or Chat.Names[row.kind] or row.channel
end

-- O jogo pode devolver o vínculo com outro código de cor: a confirmação compara o texto que se lê.
function Chat.SameText(a,b) return a==b or plain(a)==plain(b) end

function Chat.Parse(raw,channel,target,last)
    local text=raw:match("^%s*(.-)%s*$")
    if text=="" then return nil,"Digite uma mensagem." end
    if #raw>Chat.LIMIT_BYTES then return nil,"A mensagem excede o limite de 255 bytes." end
    if text:sub(1,1)=="/" then
        local command,rest=text:match("^/(%S+)%s*(.*)$")
        command=(command or ""):lower()
        target=nil
        if command=="w" or command=="t" or command=="sussurrar" then
            channel="WHISPER"
            target,text=rest:match("^(%S+)%s*(.*)$")
        elseif command=="r" then
            channel,target,text="WHISPER",last,rest
        elseif command:match("^%d+$") then
            channel,target,text="CHANNEL",tonumber(command),rest
        elseif Chat.Commands[command] then
            channel,text=Chat.Commands[command],rest
        else return nil,"Use esse comando no chat do jogo." end
    end
    if channel=="WHISPER" and (not target or target=="" or target:find("[%s%c|/]")) then
        return nil,"Informe um destinatário com /w Nome."
    end
    return {kind=channel,target=target,text=text}
end

function Chat.History()
    local items,position,draft={},1,""
    local history={}
    function history.Add(text)
        if #items==30 then table.remove(items,1) end
        items[#items+1]=text
        position=#items+1
    end
    function history.Move(delta,current)
        if position==#items+1 then draft=current end
        position=math.max(1,math.min(#items+1,position+delta))
        return items[position] or draft
    end
    return history
end

local function contains(text,word)
    return word and word~="" and (" "..text.." "):find(
        "[^%w\128-\255]"..word:gsub("(%W)","%%%1").."[^%w\128-\255]")~=nil
end

function Chat.Words(value)
    local result={}
    for part in value:gmatch("[^,]+") do
        local word=fold(part:match("^%s*(.-)%s*$"))
        if word~="" then result[#result+1]=word end
    end
    return result
end

function Chat.Highlight(row,mention,words)
    if row.protected or row.censored or row.own or not row.messageKey then return false end
    if mention and row.mention then return true end
    for _,word in ipairs(words) do
        if contains(row.messageKey,word) then return true end
    end
    return false
end

function Chat.New()
    local model = {tabs={}, active=1, query="", visible=false, bottom=true}
    for i in ipairs(Chat.Tabs) do model.tabs[i] = {rows={}, unread=0} end
    local system = System.New()
    model.tabs[System.TAB], model.system = system, system

    model.people={}
    local aliases={}
    function model.DisplayName(name)
        local base=name:match("^([^-]+)%-")
        if not base then return name end
        local names=aliases[base]
        if not names then names={}; aliases[base]=names end
        for index,full in ipairs(names) do
            if full==name then return base.."*"..(index==1 and "" or index) end
        end
        names[#names+1]=name
        return base.."*"..(#names==1 and "" or #names)
    end
    model.pending={}
    model.history=Chat.History()
    model.channel="SAY"
    -- Conversas não lidas, para o botão do canto. A aba Sistema tem o próprio número e não entra: o jogo escreve nela o
    -- tempo todo e esconderia um sussurro.
    function model.Total()
        local total = 0
        for i, tab in ipairs(model.tabs) do if i~=System.TAB then total = total + tab.unread end end
        return total
    end

    function model.Read()
        if model.visible and model.bottom and model.query == "" then
            if model.active==4 then
                local tab = model.tabs[4]
                for _, row in ipairs(tab.rows) do
                    if row.unread and row.person == model.conversation then
                        row.unread = nil
                        tab.unread = tab.unread - 1
                        if row.person then
                            local person = model.people[row.person]
                            person.unread = person.unread - 1
                        end
                    end
                end
                return
            end
            model.tabs[model.active].unread = 0
        end
    end

    function model.Select(index, query)
        model.active, model.query, model.bottom = index, fold(query or ""), true
        if index~=System.TAB then system.Leave() elseif model.visible then system.Enter() end
        model.Read()
    end

    function model.Close()
        model.visible=false
        system.Leave()
    end

    function model.Matches(row)
        if model.active==System.TAB then return system.Passes(row,model.query) end
        if model.active==4 and model.conversation and row.person~=model.conversation then return false end
        return model.query == "" or (row.key and row.key:find(model.query,1,true) ~= nil)
    end

    -- Devolve o que desenhar agora: "linha", "tudo" (o grupo mudou) ou nil.
    function model.AddSystem(row)
        local dropped=system.Add(row)
        local current=model.visible and model.active==System.TAB
        -- Uma linha escondida só pelo filtro, com a lista no fim, foi vista: o botão do tipo mostra a quantidade.
        if not current or not model.bottom or model.query~="" then
            system.unread=math.min(System.LIMIT,system.unread+1)
        end
        if not current then return end
        system.dropped=(system.dropped or 0)+(dropped and 1 or 0)
        if system.dropped>=System.STALE then return "tudo" end
        if not system.Passes(row,model.query) then return end
        if model.query=="" and row.type=="saque" and not row.protected and system.Run()>=System.GROUP then return "tudo" end
        return "linha"
    end

    function model.Add(index, row, player)
        local tab = model.tabs[index]
        if row.protected then
            if tab.protected then return end
            tab.protected = true
        elseif not row.censored then
            local text = fold(plain(row.text))
            row.key = (row.battleNetToken and "" or fold(row.sender).." ")..text
            row.messageKey=text
            row.mention=not row.own and contains(text,player)
        end
        if index==4 and not row.censored and not row.protected and not row.battleNetToken
            and (row.kind=="WHISPER" or row.kind=="WHISPER_INFORM") and row.sender~="" then
            row.person=row.sender
            if not row.own then model.last=row.sender end
            local person=model.people[row.sender] or {unread=0}
            model.people[row.sender]=person
            person.closed=false
        end
        local rows = tab.rows
        if #rows == Chat.LIMIT then
            local old = table.remove(rows,1)
            if old.protected then tab.protected = false end
            if old.unread then
                tab.unread = tab.unread - 1
                if old.person then
                    local person = model.people[old.person]
                    person.unread = person.unread - 1
                end
            end
            if old.person then
                local keep=false
                for _,entry in ipairs(rows) do if entry.person==old.person then keep=true; break end end
                if not keep and old.person~=row.person then model.people[old.person]=nil end
            end
        end
        rows[#rows+1] = row
        local current = model.visible and model.active == index
        if not row.own and (not current or not model.bottom or model.query ~= "" or not model.Matches(row)
            or (row.person and row.person~=model.conversation)) then
            if index == 4 then row.unread = true end
            if row.person then
                local person=model.people[row.person]
                person.unread=math.min(Chat.LIMIT,person.unread+1)
            end
            tab.unread = math.min(Chat.LIMIT, tab.unread+1)
        end
        return current and model.Matches(row)
    end
    return model
end
