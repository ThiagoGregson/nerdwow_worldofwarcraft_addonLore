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
function N.MoveAll(moves,onIncomplete)
    for index,move in ipairs(moves) do
        local ok,why=pcall(move)
        if not ok then
            local restored=true
            for i=index,1,-1 do
                if not pcall(moves[i],true) then restored=false end
            end
            if not restored and onIncomplete then onIncomplete() end
            error(why,0)
        end
    end
end

function N.Collect(frame,frames,skip,label,path)
    if frames[frame] or N.Restricted(frame) or skip and skip(frame) then return end
    for _,pair in ipairs(input) do method(frame,pair[2]) end
    local state={events={},label=label or "quadro de unidade",path=path or ""}
    frames[frame]=state
    method(frame,"UnregisterEvent")
    for index,child in ipairs({frame:GetChildren()}) do
        N.Collect(check(child),frames,skip,label,state.path.."/"..index)
    end
end

local function read(frame,key,...)
    local ok,value=pcall(frame[key],frame,...)
    if ok and public(value) then return value end
end
-- Depois da troca de pai, uma recusa isolada não deve invalidar a janela inteira.
local function refused(frame,state,key,visible)
    state.refused=state.refused or {}
    if state.refused[key] then return end
    state.refused[key]=true
    state.pendingRefusals=(state.pendingRefusals or 0)+1
    if visible and not state.warned and addon.Wow then
        state.warned=true
        addon.Wow.Print("O quadro do alvo recusou o desligamento e pode continuar recebendo cliques ou eventos.")
    end
end

local function report(frame,state)
    local count=state.pendingRefusals
    if not count or not addon.DiagnosticAPI then return end
    local name=read(frame,"GetName")
    if type(name)~="string" or not name:match("^[%w_%.]+$") then
        name=state.label..state.path
    end
    addon.DiagnosticAPI.Record("interface","native_unit_refused",{message=name.." • desligamento recusado"},
        {stage="mute",field=name,refusals=count})
    state.pendingRefusals=nil
end

function N.Mute(frames,events,keep,visible,all)
    if InCombatLockdown() then return end
    for frame,state in pairs(frames) do
        local removed=false
        if all and frame.UnregisterAllEvents and not (state.refused and state.refused.UnregisterAllEvents) then
            removed=pcall(frame.UnregisterAllEvents,frame)
            if not removed then refused(frame,state,"UnregisterAllEvents",false) end
        end
        for _,event in ipairs(events) do
            if not keep(frame,event) and not (state.refused and state.refused[event]) then
                if removed or pcall(frame.UnregisterEvent,frame,event) then
                    state.events[event]=true
                else
                    refused(frame,state,event,frame==visible)
                end
            end
        end
        report(frame,state)
    end
end
function N.Deafen(frames,visible)
    for frame,state in pairs(frames) do
        for _,pair in ipairs(input) do
            if not pcall(frame[pair[2]],frame,false) then
                if frame==visible and frame.EnableMouse then pcall(frame.EnableMouse,frame,false) end
                refused(frame,state,pair[2],frame==visible)
            end
        end
        report(frame,state)
    end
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
        for key in pairs(state.refused or {}) do
            unknown[#unknown+1]=name.." "..key.." recusado"
            -- A recusa da escrita não impede uma leitura pública da inscrição.
            if key:match("^[A-Z_]+$") and read(frame,"IsEventRegistered",key)==true then
                issues[#issues+1]=name.." "..key.." ativo após recusa"
            end
        end
        if plan.roots[frame] then verify("GetParent",hidden) end
        if frame~=plan.shell then verify("IsVisible",false) end
        for _,pair in ipairs(input) do verify(pair[1],false) end
        for event in pairs(state.events) do verify("IsEventRegistered",false,event) end
    end
end
