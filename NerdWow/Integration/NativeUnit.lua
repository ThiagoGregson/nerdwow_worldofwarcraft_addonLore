local _,addon=...
local N={}
addon.NativeUnit=N

-- Desligamento e devolução dos quadros de unidade do cliente, comuns ao jogador e ao alvo.
-- O cliente não enumera inscrições: cada módulo traz a lista explícita dos eventos dele, a rever a cada versão.
local input={{"IsMouseClickEnabled","SetMouseClickEnabled"},{"IsMouseMotionEnabled","SetMouseMotionEnabled"},
    {"IsMouseWheelEnabled","EnableMouseWheel"}}

local function public(value)
    return not (issecretvalue and issecretvalue(value))
end
local function eventState(frame,name)
    local result={pcall(frame.IsEventRegistered,frame,name)}
    if not result[1] then return nil,"inscrição indisponível: "..name end
    for i=2,#result do
        if not public(result[i]) then return nil,"inscrição indisponível: "..name end
    end
    return {unpack(result,2)}
end
local function inputState(frame,method)
    local value=frame[method](frame)
    assert(public(value),"permissão de entrada indisponível: "..method)
    return value
end

-- As âncoras apontam para o objeto, não para o pai: reaplicá-las mantém a peça onde o jogo a colocou.
function N.Move(frame,parent)
    local points={}
    for i=1,frame:GetNumPoints() do points[i]={frame:GetPoint(i)} end
    frame:SetParent(parent)
    if #points>0 then
        frame:ClearAllPoints()
        for _,point in ipairs(points) do frame:SetPoint(unpack(point)) end
    end
end
-- skip(frame): peças que o módulo não toca, com os filhos delas.
function N.Snapshot(frame,frames,skip)
    if frames[frame] or skip and skip(frame) then return end
    local state={input={},events={}}
    frames[frame]=state
    for i,pair in ipairs(input) do state.input[i]=inputState(frame,pair[1]) end
    for _,child in ipairs({frame:GetChildren()}) do N.Snapshot(child,frames,skip) end
end
-- keep(frame,evento): inscrições que continuam.
function N.MutePlan(frames,events,keep)
    local changes={}
    for frame,state in pairs(frames) do
        if frame:GetScript("OnEvent") then
            for _,name in ipairs(events) do
                if not keep(frame,name) then
                    local registered,reason=eventState(frame,name)
                    assert(registered,reason)
                    if registered[1] then changes[#changes+1]={frame=frame,state=state,name=name,registered=registered} end
                end
            end
        end
    end
    return changes
end
function N.Mute(frames,events,keep)
    for _,change in ipairs(N.MutePlan(frames,events,keep)) do
        change.frame:UnregisterEvent(change.name)
        change.state.events[change.name]=change.registered
    end
end
function N.Deafen(frames)
    for frame in pairs(frames) do
        for _,pair in ipairs(input) do if inputState(frame,pair[1]) then frame[pair[2]](frame,false) end end
    end
end
function N.Revive(frames)
    for frame,state in pairs(frames) do
        for name,args in pairs(state.events) do
            if #args>1 then frame:RegisterUnitEvent(name,unpack(args,2)) else frame:RegisterEvent(name) end
        end
        for i,pair in ipairs(input) do
            if inputState(frame,pair[1])~=state.input[i] then frame[pair[2]](frame,state.input[i]) end
        end
    end
end
function N.Verify(frames)
    for frame,state in pairs(frames) do
        for name,args in pairs(state.events) do
            local actual,reason=eventState(frame,name)
            if not actual then return false,reason end
            for i,value in ipairs(args) do if actual[i]~=value then return false,name end end
        end
        for i,pair in ipairs(input) do if inputState(frame,pair[1])~=state.input[i] then return false,pair[1] end end
    end
    return true
end
function N.Audit(frames,events,keep,issues,owner)
    for frame in pairs(frames) do
        local name=frame:GetName() or "filho do "..owner
        for _,pair in ipairs(input) do
            local ok,value=pcall(inputState,frame,pair[1])
            if not ok then issues[#issues+1]=name.." "..pair[1].." indisponível"
            elseif value then issues[#issues+1]=name.." mouse ativo" end
        end
        for _,event in ipairs(events) do
            if not keep(frame,event) then
                local registered,reason=eventState(frame,event)
                if not registered then issues[#issues+1]=name.." "..reason
                elseif registered[1] then issues[#issues+1]=name.." "..event end
            end
        end
    end
end
