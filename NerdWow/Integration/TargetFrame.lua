local _,addon=...
local V,U,F=addon.TargetView,addon.UnitView,addon.UnitFrame
local unit="target"
local RANK={elite="Elite",rare="Raro",rareelite="Raro elite",worldboss="Chefe"}

-- O mesmo critério do cliente (Shared/TargetFrame.lua).
local function present() return UnitExists(unit)==true or UnitIsVisible(unit)==true end
local function public(value) if not U.Secret(value) then return value end end

local function health(c) U.Health(c.view,unit) end
local function power(c) U.Power(c.view,unit) end
-- Reação, morte e posse do abate são públicas no 12.1.7. Neutro que pode ser atacado conta como hostil.
local function mood()
    if public(UnitIsDeadOrGhost(unit))==true then return "dead",true end
    if public(UnitIsConnected(unit))==false or not public(UnitPlayerControlled(unit)) and public(UnitIsTapDenied(unit))==true then
        return "dead",false
    end
    return public(UnitCanAttack("player",unit))==true and "hostile" or "friendly",false
end
local function colors(c)
    local _,token,r,g,b=UnitPowerType(unit)
    local mode,grey=mood()
    U.Colors(c.view,mode,grey,token,r,g,b)
end
-- Tipo ou classe, quando o cliente o entrega sem proteção, e a classificação.
local function tag()
    local kind
    if UnitIsPlayer(unit) then kind=UnitClass(unit) else kind=UnitCreatureType(unit) end
    kind=public(kind)
    local rank=RANK[public(UnitClassification(unit)) or ""]
    return kind and kind~="" and rank and kind.." · "..rank or rank or kind or ""
end
local function level()
    if UnitIsCorpse(unit) then return "??" end
    if UnitIsWildBattlePet(unit) or UnitIsBattlePetCompanion(unit) then return UnitBattlePetLevel(unit) end
    local value=UnitEffectiveLevel(unit)
    if U.Secret(value) then return value end
    return value>0 and value or "??"
end
local function person(c)
    local view=c.view
    V.Head(view,UnitName(unit),tag())
    view.level:SetText(level())
    SetPortraitTexture(view.portrait,unit)
    view.quest:SetShown(UnitIsQuestBoss(unit)==true)
end
local function mark(c) V.Mark(c.view,GetRaidTargetIndex(unit)) end
local function auras(c)
    V.AuraSamples(c.view,{},true)
    V.Auras(c.view,public(UnitPlayerControlled(unit))==true or public(UnitCanAttack("player",unit))~=true)
end
local function all(c)
    local there=present()
    V.Present(c.view,there)
    if not there then return end
    c.Guard("person",person); c.Guard("health",health); c.Guard("power",power); c.Guard("colors",colors)
    c.Guard("mark",mark); c.Guard("auras",auras)
end
local function sample(c)
    local s,view=c.fixture,c.view
    V.Present(view,not s.empty)
    if s.empty then return end
    V.Head(view,s.name,s.tag); view.level:SetText(s.level); view.portrait:SetTexture(s.portrait)
    U.Sample(view,s)
    U.Colors(view,s.mode,s.mode=="dead",s.token)
    V.Mark(view,s.mark); view.quest:SetShown(s.quest==true)
    V.AuraSamples(view,s.auras or {},false)
end

local function life(c) c.Guard("health",health); c.Guard("colors",colors) end
local function who(c) c.Guard("person",person); c.Guard("colors",colors) end
local function side(c) who(c); c.Guard("auras",auras) end
local handlers={UNIT_HEALTH=life,UNIT_MAXHEALTH=life,UNIT_POWER_UPDATE=function(c) c.Guard("power",power) end,
    UNIT_POWER_FREQUENT=function(c) c.Guard("power",power) end,UNIT_NAME_UPDATE=who,UNIT_PORTRAIT_UPDATE=who,PORTRAITS_UPDATED=who,
    UNIT_LEVEL=who,UNIT_CLASSIFICATION_CHANGED=who,UNIT_FACTION=side,RAID_TARGET_UPDATE=function(c) c.Guard("mark",mark) end}
addon.TargetFrameUI=F.New({
    name="NerdWowTargetFrame",replaces="TargetFrame",label="TargetFrame",code="target",title="janela do alvo",
    option="targetFrameEnabled",attributes={unit="target"},
    native=function() return addon.NativeTarget end,
    create=function(root) return V.Create(root) end,
    measure=function(c,b,sizes) return V.Measure(c.view,b,sizes) end,
    layout=function(c,...) V.Layout(c.view,...); c.Guard("auras_layout",function() V.AuraLayout(c.view) end) end,
    events={"PLAYER_TARGET_CHANGED","RAID_TARGET_UPDATE","PORTRAITS_UPDATED"},
    unitEvents={{units={"target"},events={"UNIT_HEALTH","UNIT_MAXHEALTH","UNIT_POWER_UPDATE","UNIT_POWER_FREQUENT","UNIT_MAXPOWER",
        "UNIT_DISPLAYPOWER","UNIT_NAME_UPDATE","UNIT_PORTRAIT_UPDATE","UNIT_LEVEL","UNIT_CLASSIFICATION_CHANGED","UNIT_CONNECTION",
        "UNIT_FLAGS","UNIT_TARGETABLE_CHANGED"}},{units={"target","player"},events={"UNIT_FACTION"}}},
    refresh=all,
    sample=sample,
    tooltip=function() return present() and unit end,
    event=function(c,name)
        local handler=handlers[name]
        if not handler or not present() then return false end
        handler(c)
        return true
    end,
    -- Na casca nativa, os campos que a conjuração e o alvo do alvo leem.
    secure=function(root)
        return {{root,F.BUTTON},{TargetFrame,{"unit","spellbar","totFrame","haveToT","smallSize","buffsOnTop","elapsed",
            "GetAuraContainer","ShouldAnchorSpellBarToAuraContainer","ConfigureAuraContainer","Update"}}}
    end,
})
