local _,addon=...
local N={}
addon.NativeStatusBars=N

local CONTAINERS={"MainStatusTrackingBarContainer","SecondaryStatusTrackingBarContainer"}
local INPUT={{"IsMouseEnabled","EnableMouse"},{"IsMouseClickEnabled","EnableMouseClick"},
    {"IsMouseMotionEnabled","EnableMouseMotion"},{"IsMouseWheelEnabled","EnableMouseWheel"}}
local XP_EVENTS={"PLAYER_ENTERING_WORLD","PLAYER_XP_UPDATE","CVAR_UPDATE"}
local REP_EVENTS={"CVAR_UPDATE"}
local REST_EVENTS={"PLAYER_ENTERING_WORLD","PLAYER_XP_UPDATE","UPDATE_EXHAUSTION","PLAYER_LEVEL_UP","PLAYER_UPDATE_RESTING"}
local owned,hooked={},{}
local wantedXP,wantedRep,queued=false,false,false

local function mutable(frame)
    return frame and not (frame.IsForbidden and frame:IsForbidden()) and not (frame.IsProtected and frame:IsProtected())
end
local function mute(plan,frame,events,container)
    if mutable(frame) then plan[frame]={events=events,container=container} end
end
local function apply(frame,target)
    local saved=owned[frame]
    if not saved then
        saved={shown=frame:IsShown(),input={},events={},container=target.container,
            selected=target.container and target.container:GetShownBar()}
        owned[frame]=saved
        for i,pair in ipairs(INPUT) do if frame[pair[1]] then saved.input[i]=frame[pair[1]](frame) end end
        for _,event in ipairs(target.events or {}) do
            if frame:IsEventRegistered(event) then
                saved.events[#saved.events+1]=event
                frame:UnregisterEvent(event)
            end
        end
        for i,pair in ipairs(INPUT) do if saved.input[i]~=nil then frame[pair[2]](frame,false) end end
    end
    if frame:IsShown() then frame:Hide() end
end

local function restore(frame,saved)
    owned[frame]=nil
    for _,event in ipairs(saved.events) do frame:RegisterEvent(event) end
    for i,pair in ipairs(INPUT) do if saved.input[i]~=nil then frame[pair[2]](frame,saved.input[i]) end end
    local container=saved.container
    if container then
        local selected=container:GetShownBar()
        if frame==container then
            if selected and (saved.shown or selected~=saved.selected) then frame:Show() end
        elseif frame==selected then
            frame:Show()
        end
    elseif saved.shown then frame:Show() end
end
local function schedule()
    if queued or not (wantedXP or wantedRep or next(owned)) then return end
    queued=true
    C_Timer.After(0,function()
        queued=false
        N.Sync(wantedXP,wantedRep)
    end)
end

-- O gerenciador aloca XP, reputação, honra etc. aos mesmos contêineres. Ocultamos o contêiner
-- só enquanto exibe o tipo que substituímos. Os pós-ganchos observam as trocas e os fades nativos.
function N.Sync(xp,rep)
    wantedXP,wantedRep=xp,rep
    if InCombatLockdown() or (not xp and not rep and not next(owned)) then return end
    local plan={}
    local kinds=StatusTrackingBarInfo and StatusTrackingBarInfo.BarsEnum
    if kinds and (xp or rep) then
        for _,name in ipairs(CONTAINERS) do
            local container=rawget(_G,name)
            if mutable(container) and container.GetShownBar and container.bars then
                if not hooked[container] then
                    hooked[container]=true
                    if hooksecurefunc then
                        hooksecurefunc(container,"ApplyPendingBarToShow",schedule)
                        hooksecurefunc(container,"UpdateShownState",schedule)
                    end
                end
                local experience=container.bars[kinds.Experience]
                local reputation=container.bars[kinds.Reputation]
                if xp and mutable(experience) then
                    mute(plan,experience,XP_EVENTS,container)
                    mute(plan,experience.ExhaustionTick,REST_EVENTS)
                end
                if rep then mute(plan,reputation,REP_EVENTS,container) end
                local selected=container:GetShownBar()
                if selected and plan[selected] then mute(plan,container,nil,container) end
            end
        end
    end
    -- Restaura os filhos antes de reexpor seus contêineres.
    local containers={}
    for frame,saved in pairs(owned) do
        if not plan[frame] and mutable(frame) then
            if saved.container==frame then containers[frame]=saved else restore(frame,saved) end
        end
    end
    for frame,saved in pairs(containers) do restore(frame,saved) end
    for frame,target in pairs(plan) do apply(frame,target) end
end

function N.Targets() return owned end
