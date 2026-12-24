local _, addon = ...
local Platform = {}
addon.ConversationPlatform = Platform
local states, owned, notifications = {},{},{}
local hooked = {}
local function plain(value)
    if issecretvalue and issecretvalue(value) then error("restricted_interface") end
    return value
end
local function mutable(frame)
    if (frame.IsForbidden and plain(frame:IsForbidden()))
        or (frame.IsProtected and plain(frame:IsProtected()))
        or (frame.CanChangeProtectedState and plain(frame:CanChangeProtectedState())~=true) then
        error("native_frame_restricted")
    end
end
function Platform.Defer(callback,delay)
    if type(C_Timer)~="table" or type(C_Timer.After)~="function" then return false end
    addon.Performance.Timer("Conversation.After",C_Timer.After,delay or 0,callback)
    return true
end
function Platform.InCombat() return plain(InCombatLockdown())==true end
-- Restauração de teclado nativo adiada pelo combate aguarda o fim do bloqueio.
function Platform.HasPending() return #states>0 end
function Platform.CanPresent(retainedCombat)
    return (not plain(InCombatLockdown()) or retainedCombat==true) and UIParent~=nil and UIParent~=false
end
function Platform.RestoreNative()
    notifications={}
    local remaining,failures={},{}
    -- EnableKeyboard é tratado como restrito em combate: adia sem erro e repete no fim do bloqueio.
    local locked=Platform.InCombat()
    local api=addon.DiagnosticAPI
    local attempt=api and api.Try or pcall
    local function restore(fn,frame,value)
        local ok,fault=attempt(function() mutable(frame); fn(frame,value) end)
        if not ok then failures[#failures+1]=fault end
        return ok
    end
    for _, state in ipairs(states) do
        local ok=true
        if state.alphaChanged then
            local restored=restore(state.frame.SetAlpha,state.frame,state.alpha)
            if restored then state.alphaChanged=nil end
            ok=restored and ok
        end
        if state.mouseChanged then
            local restored=restore(state.frame.EnableMouse,state.frame,state.mouse)
            if restored then state.mouseChanged=nil end
            ok=restored and ok
        end
        for _,entry in ipairs({{"motion","SetMouseMotionEnabled"},{"click","SetMouseClickEnabled"},{"wheel","EnableMouseWheel"}}) do
            local key,method=entry[1],entry[2]
            if state[key.."Changed"] then
                local restored=restore(state.frame[method],state.frame,state[key])
                if restored then state[key.."Changed"]=nil end
                ok=restored and ok
            end
        end
        if state.keyboardChanged and locked then ok=false
        elseif state.keyboardChanged then
            local restored=restore(state.frame.EnableKeyboard,state.frame,state.keyboard)
            if restored then state.keyboardChanged=nil end
            ok=restored and ok
        end
        if state.updateChanged then
            local restored=restore(function(frame,callback) frame:SetScript("OnUpdate",callback) end,state.frame,state.update)
            if restored then state.updateChanged=nil end
            ok=restored and ok
        end
        if not ok then remaining[#remaining+1]=state end
    end
    states=remaining; owned={}
    for _,state in ipairs(states) do owned[state.frame]=state end
    if #failures>0 then
        if api then
            for index=2,#failures do api.Record("interface","native_restore_failed",failures[index],{stage="restore"}) end
            api.Raise(failures[1],"native_restore_failed")
        end
        error("native_restore_failed")
    end
end
function Platform.TakeNative(moment,onShow,retainedCombat)
    if not Platform.CanPresent(retainedCombat) then error("combat_interface") end
    local root=moment=="GOSSIP" and GossipFrame or moment=="MERCHANT" and MerchantFrame or QuestFrame
    if not root then error("native_frame_unavailable") end
    local collected,visited={},{}
    local function visit(frame)
        if visited[frame] then return end
        visited[frame]=true
        if #collected>=1024 then error("native_frame_restricted") end
        mutable(frame)
        local state=owned[frame] or {frame=frame}
        if frame==root and state.alpha==nil then
            state.alpha=plain(frame:GetAlpha())
            if type(state.alpha)~="number" then error("native_alpha_unavailable") end
        end
        if not owned[frame] then
            if frame.IsMouseEnabled then state.mouse=plain(frame:IsMouseEnabled()) end
            if frame.IsMouseMotionEnabled then state.motion=plain(frame:IsMouseMotionEnabled()) end
            if frame.IsMouseClickEnabled then state.click=plain(frame:IsMouseClickEnabled()) end
            if frame.IsMouseWheelEnabled then state.wheel=plain(frame:IsMouseWheelEnabled()) end
            if frame.IsKeyboardEnabled then state.keyboard=plain(frame:IsKeyboardEnabled()) end
        end
        if (state.mouse~=nil and type(state.mouse)~="boolean")
            or (state.keyboard~=nil and type(state.keyboard)~="boolean") then error("native_state_unavailable") end
        collected[#collected+1]=state
        if frame.GetChildren then for _, child in ipairs({frame:GetChildren()}) do visit(child) end end
    end
    visit(root)
    -- Em combate (diálogo retido), teclado nativo não é alterado: devolve à Blizzard antes de qualquer setter.
    if Platform.InCombat() then
        for _,state in ipairs(collected) do
            if state.frame.IsKeyboardEnabled and plain(state.frame:IsKeyboardEnabled()) then error("combat_interface") end
        end
    end
    -- Captura toda a transação antes da primeira alteração, inclusive filhos.
    for _,state in ipairs(collected) do
        if not owned[state.frame] then
            if #states>=1024 then error("native_frame_restricted") end
            states[#states+1]=state; owned[state.frame]=state
        end
    end
    for _, state in ipairs(collected) do
        -- EnableMouse altera os dois canais; guardar cada um permite restaurar estados assimétricos.
        if state.frame.IsMouseEnabled and plain(state.frame:IsMouseEnabled()) then
            mutable(state.frame); state.mouseChanged=true; state.frame:EnableMouse(false)
            state.motionChanged=state.motion~=nil and state.frame.SetMouseMotionEnabled~=nil
            state.clickChanged=state.click~=nil and state.frame.SetMouseClickEnabled~=nil
        end
        for _,entry in ipairs({{"motion","IsMouseMotionEnabled","SetMouseMotionEnabled"},{"click","IsMouseClickEnabled","SetMouseClickEnabled"},{"wheel","IsMouseWheelEnabled","EnableMouseWheel"}}) do
            local key,getter,setter=entry[1],entry[2],entry[3]
            if state.frame[getter] and state.frame[setter] and plain(state.frame[getter](state.frame)) then
                mutable(state.frame); state[key.."Changed"]=true; state.frame[setter](state.frame,false)
            end
        end
        if state.frame.IsKeyboardEnabled and plain(state.frame:IsKeyboardEnabled()) then
            mutable(state.frame); state.keyboardChanged=true; state.frame:EnableKeyboard(false)
        end
        -- O OnUpdate das apresentações nativas (por exemplo, cursor e repintura
        -- do vendedor) é visual. Os eventos da interação permanecem inscritos.
        if state.frame.GetScript and state.frame.SetScript then
            local update=plain(state.frame:GetScript("OnUpdate"))
            if update then
                mutable(state.frame); state.update=update; state.updateChanged=true
                state.frame:SetScript("OnUpdate",nil)
            end
        end
    end
    mutable(root); owned[root].alphaChanged=true
    root:SetAlpha(0)
    if not hooked[root] then
        mutable(root)
        root:HookScript("OnShow",addon.Performance.Wrap("Conversation.OnShow",function()
            local watch=notifications[root]
            if not watch or not watch.callback then return end
            -- Keep presentation suppressed in this event; child refresh is deferred.
            local api=addon.DiagnosticAPI
            local ok,fault=(api and api.Try or pcall)(function() mutable(root); root:SetAlpha(0) end)
            watch.callback(not ok and fault or nil,watch.moment)
        end))
        hooked[root]=true
    end
    for _,watch in pairs(notifications) do watch.callback=onShow end
    notifications[root]={callback=onShow,moment=moment}
end
function Platform.ReplacedRoots()
    local roots={}
    for frame,state in pairs(owned) do if state.alphaChanged then roots[#roots+1]=frame end end
    return roots
end
local function invoke(fn,...)
    if type(fn)~="function" then error("interaction_unavailable") end
    fn(...)
end
function Platform.Select(entry,moment,retainedCombat)
    if not Platform.CanPresent(retainedCombat) then error("combat_interface") end
    if moment=="GREETING" then
        if entry.action=="AVAILABLE" then invoke(SelectAvailableQuest,entry.value)
        elseif entry.action=="ACTIVE" then invoke(SelectActiveQuest,entry.value)
        else error("invalid_interaction") end
    elseif moment=="GOSSIP" and type(C_GossipInfo)=="table" then
        if entry.action=="AVAILABLE" then invoke(C_GossipInfo.SelectAvailableQuest,entry.value)
        elseif entry.action=="ACTIVE" then invoke(C_GossipInfo.SelectActiveQuest,entry.value)
        elseif entry.action=="OPTION_ID" then invoke(C_GossipInfo.SelectOption,entry.value)
        elseif entry.action=="OPTION_INDEX" then invoke(C_GossipInfo.SelectOptionByIndex,entry.value)
        else error("invalid_interaction") end
    else error("invalid_interaction") end
end
function Platform.Close(moment)
    if moment=="GOSSIP" and type(C_GossipInfo)=="table" then invoke(C_GossipInfo.CloseGossip)
    elseif moment=="GREETING" or moment=="OFFER" or moment=="PROGRESS" or moment=="COMPLETE" then invoke(CloseQuest)
    elseif moment=="MERCHANT" then invoke(CloseMerchant)
    else error("invalid_interaction") end
end
function Platform.QuestAction(view,key,selected,retainedCombat) return addon.QuestPlatform.Action(view,key,selected,retainedCombat) end
function Platform.KeyAllowed(retainedCombat)
    if addon.ConfigurationUI and addon.ConfigurationUI.IsOpen() then return false end
    if plain(InCombatLockdown()) and retainedCombat~=true then return false end
    if GetCurrentKeyBoardFocus and plain(GetCurrentKeyBoardFocus()) then return false end
    if plain(IsControlKeyDown()) or plain(IsAltKeyDown()) or plain(IsShiftKeyDown()) then return false end
    return true
end
