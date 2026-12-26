local _,addon=...
local UI,V={},addon.PlayerView
addon.PlayerFrameUI=UI
local listener,root,view,settings,entered,ready,pending
local fixture,restoreLayer,simulatedCombat,geometry,typesetter,blockKey
local unit="player"
local shapes,format={},nil

local function secret(value) return issecretvalue~=nil and issecretvalue(value) end
-- "184,2 mil", como no mockup. O cliente abrevia o número: a vida nunca passa por conta ou comparação daqui.
local function abbreviation()
    if not format then
        local points={}
        for _,step in ipairs({{1e9," bi"},{1e6," mi"},{1e3," mil"}}) do
            points[#points+1]={breakpoint=step[1],abbreviation=step[2],significandDivisor=step[1]/10,fractionDivisor=10,abbreviationIsGlobal=false}
        end
        format={config=CreateAbbreviateConfig(points)}
    end
    return format
end
local function amount(label,value) label:SetText(AbbreviateNumbers(value,abbreviation())) end
-- Opacidade do ponto i por uma curva do cliente: 0 antes de alcançá-lo e 1 a partir dele.
local function shape(i,max)
    local key=max*10+i
    if not shapes[key] then
        local curve=C_CurveUtil.CreateCurve()
        curve:SetType(Enum.LuaCurveType.Linear)
        curve:AddPoint(0,0); curve:AddPoint((i-.6)/max,0); curve:AddPoint((i-.4)/max,1); curve:AddPoint(1,1)
        shapes[key]=curve
    end
    return shapes[key]
end
local function class() return select(2,UnitClass("player")) end
-- Classes que podem mostrar pontos reservam a linha: a altura não muda com a forma, nem em combate.
local function mayHavePoints() local token=class(); return token=="ROGUE" or token=="DRUID" end
local function hasPoints(powerType)
    if unit=="vehicle" then return PlayerVehicleHasComboPoints and PlayerVehicleHasComboPoints()==true end
    local token=class()
    return token=="ROGUE" or token=="DRUID" and powerType==Enum.PowerType.Energy
end

local function points()
    local kind=Enum.PowerType.ComboPoints
    local powerType=UnitPowerType(unit)
    local max=mayHavePoints() and hasPoints(powerType) and UnitPowerMax(unit,kind) or 0
    -- O total pode vir protegido, conforme a restrição da unidade. Nesse caso vale o total comum.
    if secret(max) then max=5 end
    max=math.min(max,V.MAX_POINTS)
    V.Points(view,max,function(i) return UnitPowerPercent(unit,kind,false,shape(i,max)) end)
end
local function health()
    view.health.status:SetMinMaxValues(0,UnitHealthMax(unit))
    view.health.status:SetValue(UnitHealth(unit))
    amount(view.health.value,UnitHealth(unit))
    view.health.percent:SetFormattedText("%.0f%%",UnitHealthPercent(unit,true,CurveConstants.ScaleTo100))
end
local function power()
    local kind=UnitPowerType(unit)
    local max=UnitPowerMax(unit,kind)
    local empty=not secret(max) and max<=0
    view.power.value:SetShown(not empty); view.power.percent:SetShown(not empty)
    view.power.status:SetMinMaxValues(0,empty and 1 or max)
    view.power.status:SetValue(empty and 0 or UnitPower(unit,kind))
    if empty then return end
    amount(view.power.value,UnitPower(unit,kind))
    view.power.percent:SetFormattedText("%.0f%%",UnitPowerPercent(unit,kind,false,CurveConstants.ScaleTo100))
end
local function colors()
    local _,token,r,g,b=UnitPowerType(unit)
    V.Colors(view,UnitIsDeadOrGhost("player")==true,token,r,g,b)
end
local function identity()
    if fixture then return {name=fixture.name,class=fixture.class} end
    return {name=UnitName("player") or "",class=UnitClass("player") or ""}
end
local function person()
    view.name:SetText(unit=="vehicle" and UnitName("vehicle") or UnitName("player"))
    view.name:SetWidth(unit=="vehicle" and geometry.bodyWidth or math.min(geometry.nameWidth,geometry.bodyWidth))
    view.class:SetText(UnitClass("player"))
    view.class:SetShown(unit=="player" and geometry.classRoom>0)
    view.level:SetText(UnitEffectiveLevel(unit))
    SetPortraitTexture(view.portrait,unit)
end
local function sample()
    local s=fixture
    view.name:SetText(s.name); view.class:SetText(s.class); view.class:SetShown(geometry.classRoom>0); view.level:SetText(s.level)
    view.portrait:SetTexture(s.portrait)
    for _,key in ipairs({"health","power"}) do
        local b,data=view[key],s[key]
        b.status:SetMinMaxValues(0,100); b.status:SetValue(data.percent)
        b.value:SetText(data.text); b.percent:SetText(data.percent.."%")
        b.value:Show(); b.percent:Show()
    end
    V.Colors(view,s.dead==true,s.token)
    V.Points(view,s.max or 0,function(i) return i<=s.points and 1 or 0 end)
end
local function guarded(stage,fn)
    local ok,fault=addon.DiagnosticAPI.Try(fn)
    view.failed=view.failed or {}
    if ok then view.failed[stage]=nil
    elseif not view.failed[stage] then
        view.failed[stage]=true
        addon.DiagnosticAPI.Record("interface","player_frame_failed",fault,{stage=stage})
    end
end
local function refresh()
    if fixture then guarded("sample",sample); return end
    unit=UnitHasVehiclePlayerFrameUI("player") and "vehicle" or "player"
    guarded("person",person); guarded("health",health); guarded("power",power); guarded("colors",colors); guarded("points",points)
end

local function enter(self)
    if fixture then return end
    GameTooltip_SetDefaultAnchor(GameTooltip,self)
    GameTooltip:SetUnit(unit)
end
local function leave() GameTooltip:Hide() end
local function build()
    -- Um único quadro protegido. Alvo e menu de contexto são os do modelo da Blizzard, por atributos.
    root=CreateFrame("Button","NerdWowPlayerFrame",UIParent,"SecureUnitButtonTemplate")
    root:Hide()
    root:SetFrameStrata("LOW")
    root:SetAttribute("unit","player")
    root:SetAttribute("toggleForVehicle",true)
    root:SetAttribute("*type1","target")
    root:SetAttribute("*type2","togglemenu")
    root:RegisterForClicks("AnyUp")
    root:HookScript("OnEnter",addon.Performance.Wrap("PlayerFrame.OnEnter",enter))
    root:HookScript("OnLeave",addon.Performance.Wrap("PlayerFrame.OnLeave",leave))
    view=V.Create(root)
end

local function block()
    local bars=addon.ActionBarsUI
    local current=bars and bars.Block()
    if current then return current,true end
    return addon.ActionView.Block(tonumber(settings.Read("actionRows")),settings,addon.StatusBarsUI and addon.StatusBarsUI.Dock()),false
end
local function keyOf(b,joined)
    return table.concat({b.side,b.left,b.top,b.width,b.height,tostring(joined)},"|")
end
local function measure(b)
    local sizes=addon.FontAPI.Scale(settings.Read("textSize"))
    local theme=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),nil,addon.DialogueThemes.Fixed(settings.Get()))
    local g,ts=V.Measure(view,b,sizes,theme,identity(),fixture and fixture.max~=nil or not fixture and mayHavePoints())
    return g,ts,theme
end
local function place()
    local b,joined=block()
    local g,ts,theme=measure(b)
    local before=geometry
    geometry,typesetter=g,ts
    V.Layout(view,g,ts,theme,joined)
    if joined then
        local base=addon.ActionBarsUI.Surface().root:GetFrameLevel()
        root:SetFrameLevel(base+2)
    end
    view.art:SetFrameLevel(root:GetFrameLevel()+1); view.front:SetFrameLevel(root:GetFrameLevel()+2)
    blockKey=keyOf(b,joined)
    if (not before or before.left~=g.left or before.top~=g.top) and addon.CornersUI and addon.CornersUI.Schedule then
        addon.CornersUI.Schedule()
    end
end
-- Chamado por ActionBars: a janela pertence ao contorno do bloco enquanto estiver ligada.
function UI.Place(b)
    if not ready or not root then return nil end
    local ok,g=addon.DiagnosticAPI.Try(measure,b)
    return ok and g or nil
end

local common={"PLAYER_ENTERING_WORLD","PLAYER_REGEN_ENABLED","PLAYER_LEVEL_UP","PLAYER_LEVEL_CHANGED","UPDATE_SHAPESHIFT_FORM",
    "PORTRAITS_UPDATED","PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST","PLAYER_GAINS_VEHICLE_DATA","PLAYER_LOSES_VEHICLE_DATA",
    "DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED","ZONE_CHANGED_NEW_AREA","EDIT_MODE_LAYOUTS_UPDATED"}
local unitary={"UNIT_HEALTH","UNIT_MAXHEALTH","UNIT_POWER_UPDATE","UNIT_POWER_FREQUENT","UNIT_MAXPOWER","UNIT_DISPLAYPOWER",
    "UNIT_NAME_UPDATE","UNIT_PORTRAIT_UPDATE","UNIT_ENTERED_VEHICLE","UNIT_EXITED_VEHICLE","PLAYER_SPECIALIZATION_CHANGED"}
local function disable()
    local was=ready
    ready,pending,fixture=false,false,nil
    listener:UnregisterAllEvents()
    if not entered then listener:RegisterEvent("PLAYER_ENTERING_WORLD") end
    addon.FontAPI.Watch(nil,"player_frame")
    if root then
        UnregisterStateDriver(root,"visibility")
        root:Hide()
        root:SetFrameStrata("LOW")
    end
    addon.NativePlayer.Restore()
    geometry=nil
    if was then
        addon.ActionBarsUI.Layout()
        if addon.CornersUI and addon.CornersUI.Schedule then addon.CornersUI.Schedule() end
    end
end
local function apply()
    if not settings.Read("playerFrameEnabled") then disable(); return end
    if not ready then
        for _,name in ipairs(common) do listener:RegisterEvent(name) end
        for _,name in ipairs(unitary) do listener:RegisterUnitEvent(name,"player","vehicle") end
        if not entered then return end
        if not root then build() end
    end
    if restoreLayer then root:SetFrameStrata("LOW"); restoreLayer=nil end
    place()
    local first=not ready
    if first then RegisterStateDriver(root,"visibility","[petbattle] hide; show") end
    if first or pending then addon.NativePlayer.Disable() end
    ready,pending=true,false
    refresh()
    if first then addon.ActionBarsUI.Layout() end
end
function UI.Layout(notify)
    if not settings or not (notify or ready or pending) then return end
    if InCombatLockdown() or simulatedCombat then
        pending=true
        listener:RegisterEvent("PLAYER_REGEN_ENABLED")
        if notify and not simulatedCombat then addon.Wow.Print("A janela do jogador será ajustada ao sair do combate.") end
        return
    end
    local ok,fault=addon.DiagnosticAPI.Try(apply)
    if ok then return end
    if fault.message=="font_pending" then
        pending=true
        addon.FontAPI.Watch(function() addon.FontAPI.Watch(nil,"player_frame"); UI.Layout() end,"player_frame")
        return
    end
    addon.DiagnosticAPI.Record("interface","player_frame_failed",fault,{stage="layout"})
    local restored,why=addon.DiagnosticAPI.Try(disable)
    if not restored then addon.DiagnosticAPI.Record("interface","player_restore_failed",why,{stage="rollback"}) end
    addon.Wow.Print("Falha ao ajustar a janela do jogador. O retrato do jogo voltou. Use /reload se algo ficar fora do lugar.")
end
-- O bloco mudou de lugar ou de tamanho, ou as barras foram ligadas ou desligadas.
function UI.Follow()
    if not ready then return end
    local b,joined=block()
    if blockKey~=keyOf(b,joined) then UI.Layout() end
end

local handlers={UNIT_HEALTH={"health",health},UNIT_MAXHEALTH={"health",health},UNIT_POWER_UPDATE={"power",power},
    UNIT_POWER_FREQUENT={"power",power},UNIT_NAME_UPDATE={"person",person},UNIT_PORTRAIT_UPDATE={"person",person},
    PORTRAITS_UPDATED={"person",person},PLAYER_LEVEL_UP={"person",person},PLAYER_LEVEL_CHANGED={"person",person}}
local function event(_,name,source,token)
    if name=="PLAYER_ENTERING_WORLD" then entered=true end
    if name=="PLAYER_REGEN_ENABLED" then addon.NativePlayer.Resume() end
    if name=="PLAYER_ENTERING_WORLD" or name=="EDIT_MODE_LAYOUTS_UPDATED" or name=="PLAYER_REGEN_ENABLED" and pending then
        pending=true
        UI.Layout()
        return
    elseif name=="PLAYER_REGEN_ENABLED" then return
    elseif name=="DISPLAY_SIZE_CHANGED" or name=="UI_SCALE_CHANGED" or name=="ZONE_CHANGED_NEW_AREA" then UI.Layout(); return end
    if not ready or fixture then return end
    local handler=handlers[name]
    if not handler then refresh()
    elseif (name=="UNIT_POWER_UPDATE" or name=="UNIT_POWER_FREQUENT") and token=="COMBO_POINTS" then guarded("points",points)
    else guarded(handler[1],handler[2]) end
end
local observed={textSize=true,interfaceScale=true,theme=true,themeAuto=true,profile=true,actionRows=true}
function UI.Initialize(handle)
    for _,name in ipairs({"UnitHealthPercent","CreateAbbreviateConfig","C_CurveUtil","RegisterStateDriver","PlayerFrame"}) do
        if not rawget(_G,name) then return end
    end
    settings=handle
    listener=CreateFrame("Frame")
    listener:SetScript("OnEvent",addon.Performance.Wrap("PlayerFrame.OnEvent",event))
    listener:RegisterEvent("PLAYER_ENTERING_WORLD")
    handle.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key=="playerFrameEnabled" or observed[key] and settings.Read("playerFrameEnabled") then
                UI.Layout(key=="playerFrameEnabled"); return
            end
        end
    end)
end

function UI.Surface() return ready and {root=root,view=view,geometry=geometry,pending=pending,unit=unit} or nil end
-- Área ocupada, em unidades do UIParent com origem no alto à esquerda.
function UI.Bounds() return ready and geometry or nil end
function UI.UseFixture(value)
    if not ready then return end
    if InCombatLockdown() then
        if not value then fixture,restoreLayer,pending=nil,true,true; refresh() end
        return
    end
    fixture=value
    root:SetFrameStrata(value and "DIALOG" or "LOW")
    UI.Layout()
    addon.ActionBarsUI.Layout()
end
-- Campos lidos pelo modelo seguro (SecureTemplates.lua, 120107).
function UI.SecureFields()
    if not ready then return false,"janela inativa" end
    for _,frame in ipairs({root,addon.NativePlayer.Host()}) do
        for _,field in ipairs({"unit","menu","type","bar","GetAttribute","GetParent","GetID"}) do
            if not issecurevariable(frame,field) then return false,(frame:GetName() or "quadro").."."..field end
        end
    end
    return true
end
function UI.Off()
    if ready or pending or addon.NativePlayer.Active() or root and root:IsVisible() then return false end
    for _,list in ipairs({common,unitary}) do
        for _,name in ipairs(list) do if listener:IsEventRegistered(name) then return false end end
    end
    return true
end
function UI.TestCombat(value) simulatedCombat=value end
