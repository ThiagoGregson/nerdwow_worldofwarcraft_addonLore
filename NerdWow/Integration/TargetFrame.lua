local _,addon=...
local V,U,F=addon.TargetView,addon.UnitView,addon.UnitFrame
local unit="target"
local RANK={elite="Elite",rare="Raro",rareelite="Raro elite",worldboss="Chefe"}
-- Identificador do tipo de criatura (segundo retorno de UnitCreatureType). Os outros tipos não têm emblema aprovado.
local KIND={"Beast","Dragonkin","Demon","Elemental",[6]="Undead",[7]="Humanoid",[8]="Critter",[9]="Mech",[12]="Pet",[14]="Pet"}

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
    c.view.figure:SetDesaturated(grey)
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
-- Estandarte pelo mesmo critério do cliente (UnitFrameUtil). UnitIsPVP e o tipo podem chegar protegidos: a peça some.
local function banner()
    local rules=rawget(_G,"C_GameRules")
    local rule=rules and Enum.GameRule and Enum.GameRule.UnitFramePvPContextualDisabled
    if rule and rules.IsGameRuleActive(rule) then return end
    if public(UnitIsPVPFreeForAll(unit))==true then return "FFA",true end
    local faction=public(UnitFactionGroup(unit))
    if (faction=="Alliance" or faction=="Horde") and public(UnitIsPVP(unit))==true then
        return faction,faction~=public(UnitFactionGroup("player"))
    end
end
local function kind()
    if public(UnitIsGameObject(unit))==true then return "Object" end
    local _,id=UnitCreatureType(unit)
    id=public(id)
    return id and KIND[id]
end
local function insignia(c)
    -- Se uma leitura falhar, nada do alvo anterior fica na tela.
    V.Insignia(c.view,{})
    local pvp,hot=banner()
    V.Insignia(c.view,{rank=public(UnitClassification(unit)),pvp=pvp,hot=hot,kind=kind()})
end
local function person(c)
    local view=c.view
    V.Head(view,UnitName(unit),tag())
    view.level:SetText(level())
    SetPortraitTexture(view.portrait,unit)
    view.quest:SetShown(public(UnitIsQuestBoss(unit))==true and not (addon.NativeTarget.Full and addon.NativeTarget.Full()))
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
    c.Guard("insignia",insignia); c.Guard("person",person); c.Guard("health",health); c.Guard("power",power); c.Guard("colors",colors)
    c.Guard("mark",mark); c.Guard("auras",auras)
end
local function sample(c)
    local s,view=c.fixture,c.view
    if c.extras then addon.TargetExtras.Sample(c.extras,s.extras) end
    V.Present(view,not s.empty)
    if s.empty then return end
    V.Insignia(view,s)
    V.Head(view,s.name,s.tag); view.level:SetText(s.level); view.portrait:SetTexture(s.portrait or nil)
    U.Sample(view,s)
    U.Colors(view,s.mode,s.mode=="dead",s.token)
    V.Mark(view,s.mark); view.quest:SetShown(s.quest==true)
    V.AuraSamples(view,s.auras or {},false)
end

local function life(c) c.Guard("health",health); c.Guard("colors",colors) end
local function who(c) c.Guard("insignia",insignia); c.Guard("person",person); c.Guard("colors",colors) end
local function side(c) who(c); c.Guard("auras",auras) end
local handlers={UNIT_HEALTH=life,UNIT_MAXHEALTH=life,UNIT_POWER_UPDATE=function(c) c.Guard("power",power) end,
    UNIT_POWER_FREQUENT=function(c) c.Guard("power",power) end,UNIT_NAME_UPDATE=who,UNIT_PORTRAIT_UPDATE=who,PORTRAITS_UPDATED=who,
    UNIT_MODEL_CHANGED=who,UNIT_LEVEL=who,UNIT_CLASSIFICATION_CHANGED=who,UNIT_FACTION=side,RAID_TARGET_UPDATE=function(c) c.Guard("mark",mark) end,
    -- Sem apagar o retrato anterior, ele cobriria a silhueta de um alvo sem imagem.
    PLAYER_TARGET_CHANGED=function(c) c.view.portrait:SetTexture(nil); all(c) end}
addon.TargetFrameUI=F.New({
    name="NerdWowTargetFrame",replaces="TargetFrame",label="TargetFrame",code="target",title="janela do alvo",
    option="targetFrameEnabled",modeOption="targetExtras",attributes={unit="target"},
    mode=function(settings)
        if not settings.Read("targetExtras") then return false end
        local theme=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),nil,addon.DialogueThemes.Fixed(settings.Get()))
        return theme.glass==true
    end,
    prepare=function(c) addon.TargetExtras.Prepare(c,c.view.typesetter) end,
    aux=function(c,enabled) addon.TargetExtras.Use(c,enabled) end,
    preview=function(c,sample)
        if sample then addon.TargetExtras.Prepare(c,c.view.typesetter) end
        addon.TargetExtras.Sample(c.extras,sample)
        if sample then return addon.TargetExtras.Capture(c) end
    end,
    native=function() return addon.NativeTarget end,
    create=function(root) return V.Create(root) end,
    measure=function(c,b,sizes,theme) return V.Measure(c.view,b,sizes,theme) end,
    layout=function(c,...) V.Layout(c.view,...); c.Guard("auras_layout",function() V.AuraLayout(c.view) end) end,
    events={"PLAYER_TARGET_CHANGED","RAID_TARGET_UPDATE","PORTRAITS_UPDATED"},
    unitEvents={{units={"target"},events={"UNIT_HEALTH","UNIT_MAXHEALTH","UNIT_POWER_UPDATE","UNIT_POWER_FREQUENT","UNIT_MAXPOWER",
        "UNIT_DISPLAYPOWER","UNIT_NAME_UPDATE","UNIT_PORTRAIT_UPDATE","UNIT_MODEL_CHANGED","UNIT_LEVEL","UNIT_CLASSIFICATION_CHANGED","UNIT_CONNECTION",
        "UNIT_FLAGS","UNIT_TARGETABLE_CHANGED"}},{units={"target","player"},events={"UNIT_FACTION"}}},
    refresh=all,
    sample=sample,
    barText=function(c) if present() then c.Guard("health",health); c.Guard("power",power) end end,
    tooltip=function() return present() and unit end,
    event=function(c,name)
        local handler=handlers[name]
        if not handler or not present() then return false end
        handler(c)
        return true
    end,
    -- Na casca nativa, os campos que a conjuração e o alvo do alvo leem.
    secure=function(root)
        if addon.NativeTarget.Full and addon.NativeTarget.Full() then return {{root,F.BUTTON}} end
        return {{root,F.BUTTON},{TargetFrame,{"unit","spellbar","totFrame","haveToT","smallSize","buffsOnTop","elapsed",
            "GetAuraContainer","ShouldAnchorSpellBarToAuraContainer","ConfigureAuraContainer","Update"}}}
    end,
})
