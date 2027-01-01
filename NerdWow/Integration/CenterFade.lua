local _,addon=...
local F={}
addon.CenterFade=F

-- Durante o cinema, o alfa das raízes pertence ao cinema. O fundo usa os quadros de arte do suporte.
local settings,listener,timer,hover,preview
local suspended,parts,groups,refused,sensors={}, {}, {}, {}, {}
local active,dimmed,needsGroups,inCombat
local events={"PLAYER_ENTERING_WORLD","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","PLAYER_TARGET_CHANGED",
    "UNIT_ENTERED_VEHICLE","UNIT_EXITED_VEHICLE","PET_BATTLE_OPENING_START","PET_BATTLE_CLOSE"}
local function plain(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end
local function cancel()
    if timer then timer:Cancel(); timer=nil end
end
local function protect(object,fn,...)
    local ok=pcall(fn,object,...)
    if not ok and not refused[object] then
        refused[object]=true
        addon.DiagnosticAPI.Record("interface","center_fade_refused",{message="Alfa indisponível"},{stage="fade"})
    end
end
local function reset(object,state)
    if state.group then state.group:Stop() end
    object:SetAlpha(state.base)
end
local function restore()
    cancel()
    for object,state in pairs(parts) do
        protect(object,reset,state)
    end
    parts={}
    dimmed=nil
end
local function add(object,kind)
    local alpha=plain(object:GetAlpha())
    if type(alpha)~="number" then error("alfa indisponível") end
    local state={base=alpha,kind=kind}
    parts[object]=state
    local group=groups[object]
    if not group and InCombatLockdown() then needsGroups=true; return end
    if not group then
        group=object:CreateAnimationGroup()
        group:SetToFinalAlpha(true)
        group:CreateAnimation("Alpha")
        groups[object]=group
    end
    state.group=group
end
-- A área entre botões também reage ao mouse. O sensor só recebe movimento e fica abaixo das linhas.
local function track(root)
    local motion=sensors[root]
    if not motion then
        if InCombatLockdown() then needsGroups=true; return end
        motion=CreateFrame("Frame",nil,root)
        motion:SetAllPoints(root)
        motion:SetFrameLevel(root:GetFrameLevel())
        motion:SetMouseClickEnabled(false)
        motion:SetScript("OnEnter",function() F.Hover(true) end)
        motion:SetScript("OnLeave",function() F.Hover(false) end)
        sensors[root]=motion
    end
    motion:SetMouseMotionEnabled(true)
end
local function collect()
    needsGroups=false
    local bars=addon.ActionBarsUI.Surface()
    if bars then
        if not preview and settings.Read("fadeHover") then protect(bars.root,track) end
        local fixed = false
        for _,row in ipairs(bars.rows) do
            if row.fixed and row.frame:IsShown() then fixed = true end
            protect(row.frame,add,row.fixed and "fixed" or "bars")
        end
        -- A página identifica as ações que continuam visíveis na linha fixa.
        protect(bars.sign,add,fixed and "fixed" or "art")
        protect(bars.art,add,"art")
        -- A aba e a tampa entram mesmo ocultas: o mascote pode surgir com o bloco já esmaecido.
        local pet=bars.pet
        if pet then
            if not preview and settings.Read("fadeHover") then protect(pet.tab,track) end
            protect(pet.row.frame,add,pet.row.fixed and "fixed" or "bars")
            protect(pet.art,add,"art")
            protect(pet.lidArt,add,"art")
        end
        -- Os três contornos também: o driver troca um pelo outro com o bloco já esmaecido.
        local stance=bars.stance
        if stance then
            if not preview and settings.Read("fadeHover") then protect(stance.tab,track) end
            protect(stance.row.frame,add,stance.row.fixed and "fixed" or "bars")
            for _,shape in pairs(stance.shapes) do protect(shape.art,add,"art") end
        end
    end
    for _,ui in ipairs(addon.UnitFrame.list) do
        local surface=ui.Surface()
        if surface then protect(surface.root,add,"unit") end
    end
end
local function transition(object,state,to,duration)
    local group=state.group
    local from=plain(object:GetAlpha())
    if group then
        -- O alfa do quadro pode ser o de base durante a animação. Leia o progresso antes de Stop.
        if state.from and group:IsPlaying() then
            local animation=group:GetAnimations()
            local ok,progress=pcall(animation.GetSmoothProgress,animation)
            if ok and type(plain(progress))=="number" then
                from=state.from+(state.to-state.from)*progress
            end
        end
        group:Stop()
    end
    if duration>0 and group and type(from)=="number" and from~=to then
        local animation=group:GetAnimations()
        object:SetAlpha(from)
        state.from,state.to=from,to
        animation:SetDuration(duration)
        animation:SetFromAlpha(from)
        animation:SetToAlpha(to)
        group:Play()
    else
        state.from,state.to=nil,nil
        object:SetAlpha(to)
    end
end
local function paint(faded,instant)
    local what=preview or settings.Read("fadeWhat")
    local alpha=faded and (preview and .25 or settings.Read("fadeAlpha")/100) or 1
    local duration=not instant and not settings.Read("reduceMotion") and settings.Read("fadeTime")/1000 or 0
    for object,state in pairs(parts) do
        local to=state.base*(state.kind~="fixed" and (what=="all" or what==state.kind) and alpha or 1)
        protect(object,transition,state,to,duration)
    end
    dimmed=faded
end
local function wanted()
    if preview then return true end
    if settings.Read("fadeHover") and hover then return false end
    if plain(UnitInVehicle("player")) or C_PetBattles and plain(C_PetBattles.IsInBattle()) then return false end
    local combat,target=settings.Read("fadeCombat"),settings.Read("fadeTarget")
    if not combat and not target then return false end
    local outside=not inCombat
    local exists=UnitExists("target")
    local empty=not (issecretvalue and issecretvalue(exists)) and not exists
    if settings.Read("fadeJoin")=="all" then return (not combat or outside) and (not target or empty) end
    return combat and outside or target and empty
end
local function evaluate()
    if not active then return end
    if not wanted() then
        cancel()
        if dimmed then paint(false) end
    elseif not dimmed and not timer then
        local delay=settings.Read("fadeDelay")
        if preview or settings.Read("reduceMotion") or delay==0 then paint(true,preview~=nil)
        else
            timer=C_Timer.NewTimer(delay,function()
                timer=nil
                if active and wanted() then paint(true) end
            end)
        end
    end
end
local listen
local function refresh()
    if not settings then return end
    local enable=preview or settings.Read("fade") and not next(suspended)
    if not active and not enable then return end
    restore()
    for _,motion in pairs(sensors) do protect(motion,motion.SetMouseMotionEnabled,false) end
    if listener then listener:UnregisterAllEvents() end
    if not active and enable then inCombat=InCombatLockdown() end
    active=enable and true or false
    if not active then hover=nil; return end
    hover=nil
    collect()
    if not preview and settings.Read("fadeHover") then
        local bars=addon.ActionBarsUI.Surface()
        if bars and bars.root.IsMouseOver then hover=plain(bars.root:IsMouseOver()) end
        for _,bar in ipairs(bars and {bars.pet or bars.stance,bars.pet and bars.stance} or {}) do
            local tab=bar.tab
            if tab.IsMouseOver and plain(tab:IsVisible()) and plain(tab:IsMouseOver()) then hover=true end
        end
        for _,ui in ipairs(addon.UnitFrame.list) do
            local surface=ui.Surface()
            if surface and surface.root.IsMouseOver and plain(surface.root:IsMouseOver()) then hover=true end
        end
    end
    if not preview then
        if not listener then listen() end
        for _,event in ipairs(events) do listener:RegisterEvent(event) end
    end
    evaluate()
end
function F.Refresh()
    if active then refresh() end
end
function F.Suspend(reason,value)
    suspended[reason]=value and true or nil
    refresh()
end
function F.Preview(value)
    preview=value
    refresh()
end
function F.Hover(value)
    if not active or preview or not settings.Read("fadeHover") then return end
    hover=value
    evaluate()
end
listen=function()
    listener=CreateFrame("Frame")
    listener:SetScript("OnEvent",function(_,event,unit)
        if (event=="UNIT_ENTERED_VEHICLE" or event=="UNIT_EXITED_VEHICLE") and plain(unit)~="player" then return end
        -- PLAYER_REGEN_DISABLED antecede o bloqueio. A consulta ainda pode devolver falso.
        if event=="PLAYER_REGEN_DISABLED" then inCombat=true
        elseif event=="PLAYER_REGEN_ENABLED" then inCombat=false
        elseif event=="PLAYER_ENTERING_WORLD" then inCombat=InCombatLockdown(); hover=nil end
        if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_REGEN_ENABLED" and needsGroups then refresh()
        else evaluate() end
    end)
end
function F.Initialize(handle)
    settings=handle
    handle.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key=="profile" or key=="reduceMotion" or key:match("^fade") then refresh(); return end
        end
    end)
    refresh()
end
