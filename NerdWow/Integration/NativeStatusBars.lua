local _,addon=...
local N={}
addon.NativeStatusBars=N

local CONTAINERS={"MainStatusTrackingBarContainer","SecondaryStatusTrackingBarContainer"}
local INPUT={{"IsMouseEnabled","EnableMouse"},{"IsMouseClickEnabled","SetMouseClickEnabled"},
    {"IsMouseMotionEnabled","SetMouseMotionEnabled"},{"IsMouseWheelEnabled","EnableMouseWheel"}}
local XP_EVENTS={"PLAYER_ENTERING_WORLD","PLAYER_XP_UPDATE","CVAR_UPDATE"}
local REP_EVENTS={"CVAR_UPDATE"}
local REST_EVENTS={"PLAYER_ENTERING_WORLD","PLAYER_XP_UPDATE","UPDATE_EXHAUSTION","PLAYER_LEVEL_UP","PLAYER_UPDATE_RESTING"}
local owned,hooked={},{}
local wantedXP,wantedRep,queued=false,false,false

local function restricted(value)
    return (issecretvalue and issecretvalue(value)) or value==true
end
local function mutable(frame)
    if issecretvalue and issecretvalue(frame) then return false end
    return frame and not (type(frame.IsForbidden)=="function" and restricted(frame:IsForbidden()))
        and not (type(frame.IsProtected)=="function" and restricted(frame:IsProtected()))
end
local function mute(plan,frame,events,container)
    if mutable(frame) then plan[frame]={events=events,container=container} end
end
local function requireMethod(frame,name)
    assert(type(frame[name])=="function","barra nativa: método indisponível "..name)
    return frame[name]
end

-- Faz toda a leitura e verifica ambos os lados do contrato antes da primeira alteração.
local function snapshot(frame,target)
    local saved={shown=requireMethod(frame,"IsShown")(frame),input={},events={},watchedEvents=target.watchedEvents or target.events,
        eventStates={},container=target.container,
        selected=target.container and requireMethod(target.container,"GetShownBar")(target.container)}
    requireMethod(frame,"Show")
    requireMethod(frame,"Hide")
    for i,pair in ipairs(INPUT) do
        if type(frame[pair[1]])=="function" then
            requireMethod(frame,pair[2])
            saved.input[i]=frame[pair[1]](frame)
        end
    end
    for _,event in ipairs(saved.watchedEvents or {}) do
        local registered=requireMethod(frame,"IsEventRegistered")(frame,event)
        requireMethod(frame,"RegisterEvent")
        requireMethod(frame,"UnregisterEvent")
        saved.eventStates[event]=registered==true
        if registered then saved.events[#saved.events+1]=event end
    end
    return saved
end

local function setState(frame,state)
    for i,pair in ipairs(INPUT) do
        -- EnableMouse altera as duas permissões; os setters específicos vêm depois.
        local value=state.input[i]
        if value~=nil and requireMethod(frame,pair[1])(frame)~=value then requireMethod(frame,pair[2])(frame,value) end
    end
    for event,value in pairs(state.eventStates) do
        if (requireMethod(frame,"IsEventRegistered")(frame,event)==true)~=value then
            requireMethod(frame,value and "RegisterEvent" or "UnregisterEvent")(frame,event)
        end
    end
    if requireMethod(frame,"IsShown")(frame)~=state.shown then requireMethod(frame,state.shown and "Show" or "Hide")(frame) end
end

local function verifyState(frame,state)
    for i,pair in ipairs(INPUT) do
        if state.input[i]~=nil then
            assert(requireMethod(frame,pair[1])(frame)==state.input[i],"barra nativa: entrada divergente "..pair[1])
        end
    end
    for event,value in pairs(state.eventStates) do
        assert((requireMethod(frame,"IsEventRegistered")(frame,event)==true)==value,"barra nativa: evento divergente "..event)
    end
    assert(requireMethod(frame,"IsShown")(frame)==state.shown,"barra nativa: visibilidade divergente")
end

local function restoredState(frame,saved)
    local state={shown=saved.shown,input=saved.input,eventStates=saved.eventStates}
    local container=saved.container
    if container then
        local selected=requireMethod(container,"GetShownBar")(container)
        if selected~=saved.selected then
            if frame==container then state.shown=selected~=nil
            else state.shown=frame==selected end
        end
    end
    return state
end

local function mutedState(saved)
    local state={shown=false,input={},eventStates={}}
    for index in pairs(saved.input) do state.input[index]=false end
    for event in pairs(saved.eventStates) do state.eventStates[event]=false end
    return state
end
local selectedBars={}
local function schedule(container)
    if queued or not (wantedXP or wantedRep or next(owned)) then return end
    -- UpdateShownState também roda quando nada mudou no contêiner.
    if container and selectedBars[container]==container:GetShownBar() and not container:IsShown()
        and owned[container] then return end
    queued=true
    addon.Performance.Timer("NativeStatusBars.After",C_Timer.After,0,function()
        queued=false

        local ok,fault=addon.DiagnosticAPI.Try(N.Sync,wantedXP,wantedRep)
        if not ok then addon.DiagnosticAPI.Record("interface","status_bars_failed",fault,{stage="native_status_bars"}) end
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
            if mutable(container) and type(container.GetShownBar)=="function" and type(container.bars)=="table" then
                if not hooked[container] then
                    hooked[container]=true
                    if hooksecurefunc then
                        if type(container.ApplyPendingBarToShow)=="function" then hooksecurefunc(container,"ApplyPendingBarToShow",addon.Performance.Wrap("NativeStatusBars.hook.ApplyPendingBarToShow",schedule)) end
                        if type(container.UpdateShownState)=="function" then hooksecurefunc(container,"UpdateShownState",addon.Performance.Wrap("NativeStatusBars.hook.UpdateShownState",schedule)) end
                    end
                end
                local experience=container.bars[kinds.Experience]
                local reputation=container.bars[kinds.Reputation]
                if xp and mutable(experience) then
                    mute(plan,experience,XP_EVENTS,container)
                    local tick=experience.ExhaustionTick
                    mute(plan,tick,REST_EVENTS)
                    if mutable(tick) and not hooked[tick] then
                        local function hideTick(self)
                            if owned[self] and wantedXP and not InCombatLockdown() and self:IsShown() then self:Hide() end
                        end
                        -- SetShown(true) sob um pai oculto não dispara OnShow.
                        if hooksecurefunc and type(tick.UpdateTickPosition)=="function" then
                            hooksecurefunc(tick,"UpdateTickPosition",addon.Performance.Wrap("NativeStatusBars.hook.UpdateTickPosition",hideTick))
                        end
                        if tick.HookScript then tick:HookScript("OnShow",addon.Performance.Wrap("NativeStatusBars.OnShow",hideTick)) end
                        hooked[tick]=true
                    end
                end
                if rep then mute(plan,reputation,REP_EVENTS,container) end
                local selected=container:GetShownBar()
                selectedBars[container]=selected
                if selected and plan[selected] then mute(plan,container,nil,container) end
            end
        end
    end
    -- Restaura os filhos antes de reexpor seus contêineres.
    local changes,containers={},{}
    for frame,saved in pairs(owned) do
        if not plan[frame] then
            assert(mutable(frame),"barra nativa: quadro indisponível para restauração")
            local change={frame=frame,before=snapshot(frame,saved),after=restoredState(frame,saved),saved=saved}
            if saved.container==frame then containers[#containers+1]=change else changes[#changes+1]=change end
        end
    end
    for _,change in ipairs(containers) do changes[#changes+1]=change end
    for frame,target in pairs(plan) do
        local before=snapshot(frame,target)
        local saved=owned[frame] or before
        changes[#changes+1]={frame=frame,before=before,after=mutedState(saved),saved=saved,keep=true}
    end
    -- Publica a posse somente quando todas as mutações foram verificadas. Uma falha recompõe os quadros já tocados.
    local ok,fault=pcall(function()
        for _,change in ipairs(changes) do setState(change.frame,change.after) end
        for _,change in ipairs(changes) do verifyState(change.frame,change.after) end
    end)
    if not ok then
        local rollback={}
        for i=#changes,1,-1 do
            local entry=changes[i]
            local restored,why=pcall(setState,entry.frame,entry.before)
            if not restored then
                owned[entry.frame]=owned[entry.frame] or entry.saved
                rollback[#rollback+1]=tostring(why)
            end
        end
        -- Outra mutação pode ter alterado um filho; confira o conjunto depois da compensação.
        for i=1,#changes do
            local entry=changes[i]
            local restored,why=pcall(verifyState,entry.frame,entry.before)
            if not restored then
                owned[entry.frame]=owned[entry.frame] or entry.saved
                rollback[#rollback+1]=tostring(why)
            end
        end
        error(tostring(fault)..(#rollback>0 and " | restauração pendente: "..table.concat(rollback,"; ") or ""),0)
    end
    for _,change in ipairs(changes) do owned[change.frame]=change.keep and change.saved or nil end
end

function N.Reconcile()
    if next(owned) then N.Sync(wantedXP,wantedRep) end
end
function N.Targets() return owned end
