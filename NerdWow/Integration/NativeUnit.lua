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
local function check(value)
    assert(public(value),"dado protegido")
    return value
end
local function method(frame,key)
    assert(type(frame[key])=="function","método ausente: "..key)
end

function N.Restricted(frame)
    return frame.IsForbidden and check(frame:IsForbidden())
        or frame.GetObjectType and check(frame:GetObjectType())=="AuraContainer"
end

-- Prepare todas as mudanças antes de trocar o primeiro pai. A âncora continua apontando para o objeto original.
function N.PlanMove(frame,parent,keepPoints)
    assert(not N.Restricted(frame),"quadro restrito")
    method(frame,"SetParent")
    local home=assert(check(frame:GetParent()),"pai indisponível")
    local points={}
    for i=1,keepPoints and 0 or check(frame:GetNumPoints()) do
        local point={frame:GetPoint(i)}
        for j=1,5 do check(point[j]) end
        points[i]=point
    end
    if #points>0 then
        method(frame,"ClearAllPoints")
        method(frame,"SetPoint")
    end
    return function(undo)
        frame:SetParent(undo and home or parent)
        if #points>0 then
            frame:ClearAllPoints()
            for _,point in ipairs(points) do frame:SetPoint(unpack(point,1,5)) end
        end
    end
end

-- Se uma troca de pai falhar, desfaz as anteriores antes de chegar às inscrições.
function N.MoveAll(moves)
    for index,move in ipairs(moves) do
        local ok,why=pcall(move)
        if not ok then
            for i=index,1,-1 do pcall(moves[i],true) end
            error(why,0)
        end
    end
end

function N.Collect(frame,frames,skip)
    if frames[frame] or N.Restricted(frame) or skip and skip(frame) then return end
    for _,pair in ipairs(input) do method(frame,pair[2]) end
    local state={events={}}
    frames[frame]=state
    method(frame,"UnregisterEvent")
    for _,child in ipairs({frame:GetChildren()}) do N.Collect(check(child),frames,skip) end
end

function N.Mute(frames,events,keep)
    if InCombatLockdown() then return end
    for frame,state in pairs(frames) do
        for _,event in ipairs(events) do
            if not keep(frame,event) then
                frame:UnregisterEvent(event)
                state.events[event]=true
            end
        end
    end
end
function N.Deafen(frames)
    for frame in pairs(frames) do
        for _,pair in ipairs(input) do frame[pair[2]](frame,false) end
    end
end

local function read(frame,key,...)
    local ok,value=pcall(frame[key],frame,...)
    if ok and public(value) then return value end
end
function N.Audit(plan,hidden,issues,unknown,owner)
    for frame,state in pairs(plan.frames) do
        local name=read(frame,"GetName") or read(frame,"GetDebugName") or "filho de "..owner
        local function verify(key,expected,event)
            local value
            if event then value=read(frame,key,event) else value=read(frame,key) end
            local label=name.." "..(event or key)
            if value==nil then unknown[#unknown+1]=label
            elseif value~=expected then issues[#issues+1]=label end
        end
        if plan.roots[frame] then verify("GetParent",hidden) end
        if frame~=plan.shell then verify("IsVisible",false) end
        for _,pair in ipairs(input) do verify(pair[1],false) end
        for event in pairs(state.events) do verify("IsEventRegistered",false,event) end
    end
end
