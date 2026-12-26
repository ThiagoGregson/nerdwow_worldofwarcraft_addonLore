local _,addon=...
local V,U,F=addon.PlayerView,addon.UnitView,addon.UnitFrame
local shapes={}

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
local function hasPoints(unit,powerType)
    if unit=="vehicle" then return PlayerVehicleHasComboPoints and PlayerVehicleHasComboPoints()==true end
    local token=class()
    return token=="ROGUE" or token=="DRUID" and powerType==Enum.PowerType.Energy
end

-- A lista é lida só para o Ladino do tema aprovado. Um índice secreto invalida o destaque inteiro.
local function chargedPoints(c,unit,max)
    if max==0 or unit~="player" or not c.view.chargedStyle or class()~="ROGUE" or not GetUnitChargedPowerPoints then return end
    local ok,indices=pcall(GetUnitChargedPowerPoints,unit)
    if not ok or U.Secret(indices) or type(indices)~="table" or canaccesstable and not canaccesstable(indices) then return end
    local charged={}
    for i=1,V.MAX_POINTS do
        local index=rawget(indices,i)
        if U.Secret(index) then return end
        if index==nil then break end
        if type(index)~="number" then return end
        charged[index]=true
    end
    return charged
end

local function points(c)
    local unit,kind=c.unit,Enum.PowerType.ComboPoints
    local powerType=UnitPowerType(unit)
    local max=mayHavePoints() and hasPoints(unit,powerType) and UnitPowerMax(unit,kind) or 0
    -- O total pode vir protegido, conforme a restrição da unidade. Nesse caso vale o total comum.
    if U.Secret(max) then max=5 end
    max=math.min(max,V.MAX_POINTS)
    V.Points(c.view,max,function(i) return UnitPowerPercent(unit,kind,false,shape(i,max)) end,chargedPoints(c,unit,max))
end
local function health(c) U.Health(c.view,c.unit) end
local function power(c) U.Power(c.view,c.unit) end
local function tint(view,dead,...) U.Colors(view,dead and "dead" or "friendly",dead,...) end
local function colors(c)
    local _,token,r,g,b=UnitPowerType(c.unit)
    tint(c.view,UnitIsDeadOrGhost("player")==true,token,r,g,b)
end
local function identity(c)
    if c.fixture then return {name=c.fixture.name,class=c.fixture.class} end
    return {name=UnitName("player") or "",class=UnitClass("player") or ""}
end
local function person(c)
    local view,unit,geometry=c.view,c.unit,c.geometry
    view.name:SetText(unit=="vehicle" and UnitName("vehicle") or UnitName("player"))
    view.name:SetWidth(unit=="vehicle" and geometry.bodyWidth or math.min(geometry.nameWidth,geometry.bodyWidth))
    view.class:SetText(UnitClass("player"))
    view.class:SetShown(unit=="player" and geometry.classRoom>0)
    view.level:SetText(UnitEffectiveLevel(unit))
    SetPortraitTexture(view.portrait,unit)
end
local function sample(c)
    local s,view=c.fixture,c.view
    view.name:SetText(s.name); view.class:SetText(s.class); view.class:SetShown(c.geometry.classRoom>0); view.level:SetText(s.level)
    view.portrait:SetTexture(s.portrait)
    U.Sample(view,s)
    tint(view,s.dead==true,s.token)
    V.Points(view,s.max or 0,function(i) return i<=s.points and 1 or 0 end,s.charged)
end

local handlers={UNIT_HEALTH={"health",health},UNIT_MAXHEALTH={"health",health},UNIT_POWER_UPDATE={"power",power},
    UNIT_POWER_FREQUENT={"power",power},UNIT_POWER_POINT_CHARGE={"points",points},UNIT_NAME_UPDATE={"person",person},UNIT_PORTRAIT_UPDATE={"person",person},
    PORTRAITS_UPDATED={"person",person},PLAYER_LEVEL_UP={"person",person},PLAYER_LEVEL_CHANGED={"person",person}}
addon.PlayerFrameUI=F.New({
    name="NerdWowPlayerFrame",replaces="PlayerFrame",label="PlayerFrame",code="player",title="janela do jogador",
    option="playerFrameEnabled",attributes={unit="player",toggleForVehicle=true},
    native=function() return addon.NativePlayer end,
    create=function(root) return V.Create(root) end,
    measure=function(c,b,sizes,theme)
        local s=c.fixture
        local chargeSlots=s and s.charged~=nil or not s and class()=="ROGUE"
        return V.Measure(c.view,b,sizes,theme,identity(c),s and s.max~=nil or not s and mayHavePoints(),chargeSlots)
    end,
    layout=function(c,...) V.Layout(c.view,...) end,
    events={"PLAYER_LEVEL_UP","PLAYER_LEVEL_CHANGED","UPDATE_SHAPESHIFT_FORM","PORTRAITS_UPDATED","PLAYER_DEAD","PLAYER_ALIVE",
        "PLAYER_UNGHOST","PLAYER_GAINS_VEHICLE_DATA","PLAYER_LOSES_VEHICLE_DATA"},
    unitEvents={{units={"player","vehicle"},events={"UNIT_HEALTH","UNIT_MAXHEALTH","UNIT_POWER_UPDATE","UNIT_POWER_FREQUENT","UNIT_POWER_POINT_CHARGE",
        "UNIT_MAXPOWER","UNIT_DISPLAYPOWER","UNIT_NAME_UPDATE","UNIT_PORTRAIT_UPDATE","UNIT_ENTERED_VEHICLE","UNIT_EXITED_VEHICLE",
        "PLAYER_SPECIALIZATION_CHANGED"}}},
    refresh=function(c)
        c.unit=UnitHasVehiclePlayerFrameUI("player") and "vehicle" or "player"
        c.Guard("person",person); c.Guard("health",health); c.Guard("power",power); c.Guard("colors",colors); c.Guard("points",points)
    end,
    sample=sample,
    barText=function(c) c.Guard("health",health); c.Guard("power",power) end,
    tooltip=function(c) return c.unit end,
    event=function(c,name,_,token)
        local handler=handlers[name]
        if not handler then return false end
        if (name=="UNIT_POWER_UPDATE" or name=="UNIT_POWER_FREQUENT") and token=="COMBO_POINTS" then c.Guard("points",points)
        else c.Guard(handler[1],handler[2]) end
        return true
    end,
    secure=function(root) return {{root,F.BUTTON},{addon.NativePlayer.Host(),F.BUTTON}} end,
})
