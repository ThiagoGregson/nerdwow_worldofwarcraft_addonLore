local _,addon=...
-- Árvore de uma barra do jogo desligada de verdade (ADR-017): guarda eventos e mouse, silencia e devolve.
-- Só métodos de quadro. Nenhum campo nativo é escrito. O dono decide o pai e como a barra volta a aparecer.
local T={}
addon.NativeTree=T
local input={{"IsMouseClickEnabled","SetMouseClickEnabled"},{"IsMouseMotionEnabled","SetMouseMotionEnabled"},
    {"IsMouseWheelEnabled","EnableMouseWheel"}}

local function snapshot(frame,events,frames)
    if frames[frame] then return end
    local state={input={},events={}}
    frames[frame]=state
    for i,pair in ipairs(input) do state.input[i]=frame[pair[1]](frame) end
    if frame:GetScript("OnEvent") then
        -- O cliente não enumera inscrições: o dono informa os eventos que a barra usa.
        for _,name in ipairs(events) do
            local registered={frame:IsEventRegistered(name)}
            if registered[1] then state.events[name]=registered end
        end
    end
    for _,child in ipairs({frame:GetChildren()}) do snapshot(child,events,frames) end
end
function T.Snapshot(root,events)
    local frames={}
    snapshot(root,events,frames)
    return frames
end
function T.Silence(frames)
    for frame,state in pairs(frames) do
        for name in pairs(state.events) do frame:UnregisterEvent(name) end
        for _,pair in ipairs(input) do
            if frame[pair[1]](frame) then frame[pair[2]](frame,false) end
        end
    end
end
function T.Wake(frames)
    for frame,state in pairs(frames) do
        for name,args in pairs(state.events) do
            if #args>1 then frame:RegisterUnitEvent(name,unpack(args,2)) else frame:RegisterEvent(name) end
        end
        for i,pair in ipairs(input) do
            if frame[pair[1]](frame)~=state.input[i] then frame[pair[2]](frame,state.input[i]) end
        end
    end
end
function T.Verify(frames,label)
    for frame,state in pairs(frames) do
        for name in pairs(state.events) do
            assert(frame:IsEventRegistered(name),"Falha na restauração da "..label..": "..name)
        end
    end
end
function T.Audit(frames,root,issues)
    for frame,state in pairs(frames) do
        for _,pair in ipairs(input) do
            if frame[pair[1]](frame) then issues[#issues+1]=(frame:GetName() or "filho de "..root).." mouse ativo" end
        end
        for name in pairs(state.events) do
            if frame:IsEventRegistered(name) then issues[#issues+1]=root.." "..name end
        end
    end
end
