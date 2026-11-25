local _, addon = ...
local Capture = { Events = { "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_ACCEPTED",
    "QUEST_TURNED_IN", "QUEST_FINISHED", "QUEST_ITEM_UPDATE" }, RETRIES = 3, RETRY_DELAY = .1 }
addon.QuestCapture = Capture
local moments = { QUEST_DETAIL = "OFFER", QUEST_PROGRESS = "PROGRESS", QUEST_COMPLETE = "COMPLETE" }
local kinds = { OFFER = "QUEST_OFFERED", PROGRESS = "QUEST_PROGRESS_VIEWED" }
-- Eventos que encerram a oferta sem ID ainda pendente: outra interação começou ou a tela fechou.
local supersede = { QUEST_DETAIL = true, QUEST_PROGRESS = true, QUEST_COMPLETE = true, QUEST_FINISHED = true,
    GOSSIP_SHOW = true, QUEST_GREETING = true, PLAYER_LEAVING_WORLD = true }
local function nonblank(value) return type(value) == "string" and value:find("%S") ~= nil end
local function hasText(raw)
    return raw and (nonblank(raw.quest.title) or nonblank(raw.quest.description) or nonblank(raw.quest.objectiveText))
end
local function sameText(left, right)
    for _, field in ipairs({ "title", "description", "objectiveText" }) do
        if left.quest[field] ~= right.quest[field] then return false end
    end
    return true
end
function Capture.New(options)
    local session, api = options.Session, options.API
    local _, code = api.ObserveSelection(session.SelectReward)
    options.Issue(code)
    local handle = {}
    local pending, noticed = nil, false
    local function observe(moment, raw, failure, detail)
        local model, field
        if raw then model, failure, field = session.Observe(raw) end
        if not model then
            session.Close()
            options.Warn(failure or "api_unavailable", { captureType = kinds[moment], field = field or "payload.quest.id",
                detail = detail, model = raw })
            return false
        end
        -- COMPLETE só vira evento na entrega confirmada (QUEST_TURNED_IN).
        if kinds[moment] then options.Append(kinds[moment], model) end
        return true
    end
    -- Oferta sem ID após as tentativas: preserva o texto num tipo próprio, sem inventar ID.
    local function flush()
        local current = pending
        pending = nil
        if not current then return end
        if not noticed then
            noticed = true
            if options.Notice then
                options.Notice("quest_id_unavailable", { captureType = addon.QuestDialogue.UNIDENTIFIED,
                    field = "payload.quest.id", detail = current.startItemID and "quest_id_unavailable: oferta iniciada por item" or nil })
            end
        end
        local raw = current.raw
        local text = { title = raw.quest.title, description = raw.quest.description, objectiveText = raw.quest.objectiveText }
        local model = addon.QuestDialogue.ValidateUnidentified({ moment = "OFFER", quest = text, rewards = raw.rewards,
            npc = raw.npc, location = raw.location, startItemID = current.startItemID })
        -- Um campo de contexto inválido não pode custar a lore lida.
        model = model or addon.QuestDialogue.ValidateUnidentified({ moment = "OFFER", quest = text,
            startItemID = current.startItemID })
        if model then options.Append(addon.QuestDialogue.UNIDENTIFIED, model) end
    end
    local function retry(token)
        if not pending or pending.token ~= token then return end
        pending.attempts = pending.attempts + 1
        local raw, failure, detail = api.Read("OFFER", pending.startItemID)
        options.Issue(failure)
        if raw and raw.quest.id then
            pending = nil
            if observe("OFFER", raw, failure, detail) and options.Updated then options.Updated("OFFER") end
            return
        end
        if hasText(raw) then pending.raw = raw end
        if pending.attempts >= Capture.RETRIES or not options.Defer
            or not options.Defer(function() retry(token) end, Capture.RETRY_DELAY) then
            flush()
        end
    end
    function handle.Handle(event, questID, experience, money)
        local raw, failure, detail
        if pending and supersede[event] then
            if event == "QUEST_DETAIL" then
                raw, failure, detail = api.Read("OFFER", questID)
                -- A mesma oferta agora identificada substitui a pendência sem gravá-la degradada.
                if raw and raw.quest.id and sameText(raw, pending.raw) then pending = nil end
            end
            flush()
        end
        if event == "PLAYER_LEAVING_WORLD" then session.Reset(); return false end
        if event == "GOSSIP_SHOW" or event == "QUEST_GREETING" then session.Close(); return false end
        if event == "QUEST_FINISHED" then session.Close(); return true end
        local moment, expectedID = moments[event]
        if event == "QUEST_ITEM_UPDATE" then
            local current = session.GetCurrent()
            if not current then return true end
            moment, expectedID = current.moment, current.quest.id
        end
        if moment then
            if not raw then raw, failure, detail = api.Read(moment, event == "QUEST_DETAIL" and questID or nil) end
            options.Issue(failure)
            if raw and expectedID and raw.quest.id ~= expectedID then return true end
            if moment == "OFFER" and raw and not raw.quest.id then
                session.Close()
                local token = {}
                pending = { raw = raw, attempts = 0, token = token, startItemID = raw.startItemID }
                if not options.Defer or not options.Defer(function() retry(token) end, Capture.RETRY_DELAY) then flush() end
                return true
            end
            observe(moment, raw, failure, detail)
            return true
        elseif event == "QUEST_ACCEPTED" or event == "QUEST_TURNED_IN" then
            local info, model, field
            info, failure, detail = api.EventInfo(questID, experience, money)
            options.Issue(failure)
            if not info then options.Warn(failure or "api_unavailable", {field="payload.quest.id",detail=detail}); return true end
            local kind = event == "QUEST_ACCEPTED" and "QUEST_ACCEPTED" or "QUEST_COMPLETED"
            local fallback
            fallback, failure, detail = api.ReadLog(info.questID, addon.QuestDialogue.Moment(kind))
            options.Issue(failure)
            model, failure, field = session.ForEvent(kind, info.questID, fallback, api.Location(), info.money, info.experience)
            if not model then options.Warn(failure or "invalid_dialogue",{captureType=kind,field=field,detail=detail,model=fallback}); return true end
            options.Append(kind, model)
            return true
        end
        return false
    end
    return handle
end
