local t=...
local equal=t.equal
local function noop() end
-- Valor protegido: chega aos widgets do cliente, mas qualquer conta, comparação ou texto montado em Lua falha.
local meta={}
for _,name in ipairs({"__add","__sub","__mul","__div","__mod","__pow","__unm","__lt","__le","__concat","__len","__tostring","__index","__call","__eq"}) do
    meta[name]=function() error("operação com valor protegido: "..name,2) end
end
local isSecret=setmetatable({},{__mode="k"})
local function secret() local value=setmetatable({},meta); isSecret[value]=true; return value end

local function playerScene(width,height,options)
    options=options or {}
    local s=t.configuration.cornersScene(width,height,{chat=false})
    local e,n=s.r.env,s.n
    local create=e.CreateFrame
    s.native,s.nativeCalls=true,0
    e.CreateFrame=function(kind,name,parent,template,id)
        assert(not s.combat,"quadro criado em combate")
        local f=create(kind,name,parent,template)
        if not parent then s.listener=f end
        function f:UnregisterAllEvents() self.events={} end
        function f:IsEventRegistered(event) return self.events~=nil and self.events[event]~=nil end
        function f:RegisterUnitEvent(event,...) self.events=self.events or {}; self.events[event]={...} end
        f.GetName=function() return name end
        -- A barra do cliente guarda o valor sem comparar; a do simulador comparava com o anterior.
        if kind=="StatusBar" then function f:SetValue(value) self.value=value end end
        local texture,label=f.CreateTexture,f.CreateFontString
        function f:CreateTexture(...) local o=texture(self,...); function o:SetDesaturated(value) self.desaturated=value end; return o end
        function f:CreateFontString(...)
            local o=label(self,...)
            function o:SetFormattedText(pattern,...)
                self.pattern,self.arguments=pattern,{...}
                for _,value in ipairs(self.arguments) do if isSecret[value] then self.text=value; return end end
                self.text=pattern:format(...)
            end
            return o
        end
        if template and template:find("Secure",1,true) then
            for _,method in ipairs({"Show","Hide","SetPoint","SetSize","SetFrameLevel","SetFrameStrata","ClearAllPoints","SetAttribute"}) do
                local original=f[method]
                f[method]=function(self,...) assert(not s.combat,method.." em combate"); return original(self,...) end
            end
        end
        return f
    end
    -- As texturas e os textos do cliente aceitam valores protegidos.
    e.issecretvalue=function(value) return isSecret[value]==true end
    e.RegisterStateDriver=function(frame,key,rule) assert(not s.combat); frame.driver=key.." "..rule; frame:Show() end
    e.UnregisterStateDriver=function(frame) assert(not s.combat); frame.driver=nil end
    e.Enum={PowerType={Mana=0,Rage=1,Energy=3,ComboPoints=4},LuaCurveType={Linear=1}}
    e.PlayerFrame={}
    e.CurveConstants={ScaleTo100={}}
    e.C_CurveUtil={CreateCurve=function() local c={points={}}; c.SetType=noop
        function c:AddPoint(x,y) self.points[#self.points+1]={x,y} end; return c end}
    e.CreateAbbreviateConfig=function(points) return {points=points} end
    e.AbbreviateNumbers=function(value,format) assert(format.config.points[3].abbreviation==" mil"); s.abbreviated=value; return s.shown or secret() end
    e.BreakUpLargeNumbers=function(value)
        s.complete=value
        if isSecret[value] then return secret() end
        local reversed=string.format("%.0f",value):reverse():gsub("(%d%d%d)","%1.")
        return (reversed:reverse():gsub("^%.",""))
    end
    e.UnitHealthMissing=function() return s.missing or secret() end
    e.UnitPowerMissing=function() return s.powerMissing or secret() end
    s.unit={player={name="Lunaris",level=80,power=0,token="MANA",max=100,points=5},vehicle={name="Tanque",level=70,power=3,token="ENERGY",max=100,points=5}}
    s.class={"Druida","DRUID"}
    e.UnitClass=function() return s.class[1],s.class[2] end
    e.UnitName=function(unit) return s.unit[unit].name end
    e.UnitEffectiveLevel=function(unit) return s.unit[unit].level end
    e.UnitPowerType=function(unit) return s.unit[unit].power,s.unit[unit].token end
    e.UnitHasVehiclePlayerFrameUI=function() return s.vehicle==true end
    e.PlayerVehicleHasComboPoints=function() return false end
    e.UnitIsDeadOrGhost=function() return s.dead==true end
    e.UnitHealth=function(unit) s.read=unit; return s.health or secret() end
    e.UnitHealthMax=function(unit) return unit=="vehicle" and secret() or 200000 end
    e.UnitHealthPercent=function(_,_,curve) assert(curve==e.CurveConstants.ScaleTo100); return s.percent or secret() end
    e.UnitPower=function(_,kind) s.kind=kind; return secret() end
    e.UnitPowerMax=function(unit,kind) return unit=="vehicle" and secret() or kind==4 and s.unit[unit].points or s.unit[unit].max end
    e.UnitPowerPercent=function(_,kind,_,curve) if kind==4 then s.curves=s.curves or {}; s.curves[#s.curves+1]=curve end; return secret() end
    s.portraits=0
    e.SetPortraitTexture=function(texture,unit) s.portraits=s.portraits+1; texture.unit=unit end
    e.GameTooltip_SetDefaultAnchor=noop; e.GameTooltip.SetUnit=function(_,unit) s.tip=unit end
    e.issecurevariable=function(frame,field) return frame.tainted~=field end
    n.Wow.RequestUnitReload=function() s.prompts=(s.prompts or 0)+1 end
    n.NativePlayer={Active=function() return not s.native end,Host=function() return {GetName=noop} end,Resume=noop,
        Disable=function() assert(not s.combat); s.native=false; s.nativeCalls=s.nativeCalls+1 end,
        Restore=function() assert(not s.combat); s.native=true end}
    s.dock={top=height-90,left=0,right=width,foot=4,seam=1}
    n.StatusBarsUI={ReferenceCorners=function() return false end,Dock=function() return s.dock end}
    s.faults={}
    n.DiagnosticAPI.Record=function(_,code,fault,context) s.faults[#s.faults+1]=code.."/"..context.stage..": "..tostring(fault.message) end
    t.loadModule("Integration/ActionView.lua",n,e)
    -- A vista das barras sem os botões: basta o couro, o aro e as medidas.
    n.ActionView.RefreshMenus=noop
    local bars={frame=e.CreateFrame("Frame","NerdWowActionBars",e.UIParent)}
    n.ActionView.Dock(bars)
    bars.exit=e.CreateFrame("Button",nil,bars.frame)
    s.bars,s.barsOn=bars,options.bars~=false
    n.ActionBarsUI={Block=function() return s.barsOn and bars.block or nil end,Surface=function() return s.barsOn and {root=bars.frame} or nil end,
        Layout=function()
            if not s.barsOn then return end
            n.ActionView.Layout(bars,{},tonumber(s.settings.Read("actionRows")),s.settings,s.dock,n.PlayerFrameUI and n.PlayerFrameUI.Place,
                n.TargetFrameUI and n.TargetFrameUI.Place)
            if n.UnitFrame then n.UnitFrame.Follow() end
        end}
    if s.barsOn then n.ActionBarsUI.Layout() end
    s.settings.Subscribe(function() n.ActionBarsUI.Layout() end)
    for _,name in ipairs({"UnitView","PlayerView","UnitFrame","PlayerFrame"}) do t.loadModule("Integration/"..name..".lua",n,e) end
    s.player=n.PlayerFrameUI
    s.player.Initialize(s.settings)
    local own=s.listener
    function s.event(name,...) own.scripts.OnEvent(own,name,...) end
    if options.player==false then s.settings.Set("playerFrameEnabled",false) end
    s.event("PLAYER_ENTERING_WORLD")
    s.clean=function() equal(table.concat(s.faults," | "),"") end
    return s
end

t.test("janela do jogador: quadro seguro, valores protegidos, forma, nível, morte e veículo",function()
    local s=playerScene(1920,1080)
    s.clean()
    local ui=s.player
    local v=assert(ui.Surface()).view
    local root=ui.Surface().root
    equal(root.template,"SecureUnitButtonTemplate"); equal(root:GetAttribute("unit"),"player")
    equal(root:GetAttribute("*type1"),"target"); equal(root:GetAttribute("*type2"),"togglemenu")
    equal(root:GetAttribute("toggleForVehicle"),true); equal(root.clicks,"AnyUp")
    equal(root.driver,"visibility [petbattle] hide; show"); equal(s.native,false)
    assert(ui.SecureFields()); root.tainted="unit"; assert(not ui.SecureFields()); root.tainted=nil
    -- Todos os valores protegidos chegaram inteiros aos widgets. Qualquer conta teria virado falha registrada.
    assert(isSecret[v.health.status.value] and isSecret[v.power.status.value] and isSecret[s.abbreviated])
    assert(isSecret[v.health.value.text]); equal(v.health.status.maximum,200000)
    equal(v.name.text,"Lunaris"); equal(v.class.text,"Druida"); equal(v.level.text,80)
    for _,frame in ipairs({root,v.art,v.front,v.health.status,v.power.status}) do equal(frame.scripts.OnUpdate,nil) end
    -- Druida em mana: sem pontos. Na forma de energia, cinco estrelas com a opacidade vinda da curva do cliente.
    assert(not v.pips[1].off.shown)
    s.unit.player.power,s.unit.player.token=3,"ENERGY"
    local height=root.height
    s.combat=true
    s.event("UNIT_DISPLAYPOWER","player"); s.clean()
    equal(root.height,height)
    for i=1,7 do equal(v.pips[i].off.shown,i<=5) end
    assert(isSecret[v.pips[5].on.alpha])
    local third=s.curves[3].points
    assert(third[2][1]>2/5 and third[2][2]==0 and third[3][1]<3/5 and third[3][2]==1)
    local before=#s.curves
    s.event("UNIT_POWER_FREQUENT","player","ENERGY"); equal(#s.curves,before)
    s.event("UNIT_POWER_FREQUENT","player","COMBO_POINTS"); equal(#s.curves,before+5)
    -- Vida em combate só troca o conteúdo.
    s.read=nil; s.event("UNIT_HEALTH","player"); equal(s.read,"player")
    s.unit.player.level=81; s.event("PLAYER_LEVEL_CHANGED"); equal(v.level.text,81)
    s.unit.player.points=7; s.event("PLAYER_SPECIALIZATION_CHANGED","player"); equal(v.pips[7].off.shown,true)
    s.dead=true; s.event("PLAYER_DEAD"); equal(v.portrait.desaturated,true)
    s.dead=false; s.event("PLAYER_UNGHOST"); equal(v.portrait.desaturated,false)
    s.vehicle=true; s.event("UNIT_ENTERED_VEHICLE","player")
    equal(v.name.text,"Tanque"); equal(v.portrait.unit,"vehicle"); assert(not v.class.shown and not v.pips[1].off.shown)
    root.scripts.OnEnter(root); equal(s.tip,"vehicle")
    s.vehicle=false; s.event("UNIT_EXITED_VEHICLE","player"); equal(v.name.text,"Lunaris"); assert(v.class.shown)
    s.clean()
end)

t.test("janela do jogador: opção em combate espera, mantém a janela até a recarga",function()
    local s=playerScene(1920,1080)
    local ui=s.player
    local root=ui.Surface().root
    s.combat=true
    s.settings.Set("playerFrameEnabled",false)
    assert(ui.Surface().pending and s.native==false and root.shown and not ui.Off())
    s.combat=false; s.event("PLAYER_REGEN_ENABLED")
    assert(ui.ReloadNeeded() and s.prompts==1 and root.shown and not s.native and ui.Bounds())
    assert(next(s.listener.events) and s.bars.union.edge.k.shown)
    s.settings.Set("playerFrameEnabled",true)
    assert(not ui.ReloadNeeded() and s.nativeCalls==1)
    local fresh=playerScene(1920,1080,{player=false})
    assert(fresh.native and fresh.player.Off() and not fresh.player.Bounds() and not next(fresh.listener.events))
    fresh.n.ActionBarsUI.Layout()
    assert(fresh.bars.edge.c[1].shown and fresh.bars.union==nil)
    fresh.combat=true; fresh.settings.Set("playerFrameEnabled",true)
    assert(not fresh.player.Surface() and fresh.native)
    fresh.combat=false; fresh.event("PLAYER_REGEN_ENABLED")
    assert(fresh.player.Surface() and not fresh.native)
    fresh.player.TestVisible(false)
    assert(fresh.bars.edge.c[1].shown and not fresh.bars.union.edge.k.shown)
    fresh.player.TestVisible(nil)
    -- Mudança de tamanho durante o combate não toca no quadro protegido.
    local width=root.width
    s.combat=true; s.player.TestCombat(true)
    s.player.Layout(); equal(root.width,width); assert(ui.Surface().pending)
    s.combat=false; s.player.TestCombat(false); s.event("PLAYER_REGEN_ENABLED"); assert(not ui.Surface().pending)
    -- Falha no desenho devolve o quadro do jogo.
    s.clean()
    s.n.PlayerView.Layout=function() error("desenho inválido") end
    s.player.Layout()
    assert(not s.native and ui.Surface() and root.shown and not ui.ReloadNeeded() and s.prompts==1); assert(s.faults[1]:find("player_frame_failed/layout"))
end)

t.test("janela do jogador: contorno único, texto e área livre em três tamanhos",function()
    for _,screen in ipairs({{3440,1440},{1920,1080},{1280,720}}) do
        local s=playerScene(screen[1],screen[2])
        s.class={"Caçador de Demônios","DRUID"}; s.unit.player.name="Nomecompridoaqui"
        local v=s.player.Surface().view
        for _,size in ipairs({85,100,130}) do
            for rows=1,3 do
                s.settings.Set("textSize",size); s.settings.Set("actionRows",tostring(rows)); s.clean()
                local where=screen[1].."x"..screen[2].." "..size.."% "..rows
                local own,block=s.box(v.root),s.bars.block
                local scale=s.n.FontAPI.Scale(size)
                assert(own.left>=0 and math.abs(own.left+own.width-block.left)<.1,where)
                assert(math.abs(own.top+own.height-block.bottom)<.1 and math.abs(block.bottom-s.dock.top)<.1,where)
                equal(select(2,v.name:GetFont()),scale.name); equal(select(2,v.health.percent:GetFont()),scale.number)
                assert(v.health.frame.height>=scale.number*1.3 and v.power.frame.height>=scale.number*1.2,where)
                assert(v.health.frame.width>=scale.number*8*.5,where)
                -- Uma silhueta: o aro próprio e o das barras saem, e o canto côncavo só existe com alturas diferentes.
                assert(not v.edge.c[1].shown and not s.bars.edge.c[1].shown,where)
                local union=s.bars.union
                local level=math.abs(own.top-block.top)<.9*block.side/2.02
                equal(union.edge.k.shown,not level); equal(union.fill.shown,not level)
                assert(union.player.o==nil and union.edge.s[2].width>block.width,where)
            end
        end
        -- Os cantos pousam na faixa e sobem quando a janela chega até eles.
        s.n.CornersUI.Apply()
        local corner=s.box(s.n.CornersUI.Surface().left)
        local own=s.box(v.root)
        assert(corner.left+corner.width<=own.left+.1 or corner.top+corner.height<=own.top+.1,"canto sobre a janela em "..screen[1])
    end
end)

t.test("janela do jogador: sem as barras do addon usa couro e aro próprios",function()
    local s=playerScene(1920,1080,{bars=false})
    s.clean()
    local v=s.player.Surface().view
    assert(v.edge.c[1].shown and v.leather.c[1].shown and v.grain.shown)
    s.barsOn=true; s.n.ActionBarsUI.Layout(); s.clean()
    assert(not v.edge.c[1].shown and s.bars.union.edge.c[1].shown)
    s.player.UseFixture({name="Lunaris",class="Druida",level="80",token="MANA",portrait=1,max=5,points=3,
        health={percent=94,text="184,2 mil"},power={percent=78,text="39 mil"}})
    equal(v.health.value.text,"184,2 mil"); equal(v.power.percent.text,"78%"); equal(v.root.strata,"DIALOG")
    equal(v.pips[3].on.alpha,1); equal(v.pips[4].on.alpha,0)
    s.player.UseFixture(nil); equal(v.root.strata,"LOW"); assert(isSecret[v.health.value.text]); s.clean()
end)

-- Árvore nativa mínima, com OnShow e OnHide pela visibilidade efetiva, como no cliente.
local function nativeScene(class,options)
    local env=setmetatable({},{__index=_G})
    env._G=env
    local s={env=env,scripts=0}
    local all={}
    local function visible(f) while f do if not f.shown then return false end; f=f.parent end; return true end
    local function change(fn)
        local before={}
        for _,f in ipairs(all) do before[f]=visible(f) end
        fn()
        for _,f in ipairs(all) do if before[f]~=nil and before[f]~=visible(f) and f.watch then s.scripts=s.scripts+1 end end
    end
    local function frame(name,parent)
        local f={name=name,parent=parent,shown=true,mouse=true,events={},points={},level=3,scale=1}
        all[#all+1]=f
        local function free() assert(not s.combat,"quadro protegido mudou em combate") end
        function f:GetName() return self.name end
        function f:GetParent() return self.parent end
        function f:SetParent(value) free(); change(function() self.parent=value end) end
        function f:Show() free(); change(function() self.shown=true end) end
        function f:Hide() free(); change(function() self.shown=false end) end
        function f:SetShown(value) if value then self:Show() else self:Hide() end end
        function f:IsShown() return self.shown end
        function f:IsVisible() return visible(self) end
        function f:GetChildren() local out={}; for _,c in ipairs(all) do if c.parent==self then out[#out+1]=c end end; return unpack(out) end
        function f:GetNumPoints() return #self.points end
        function f:GetPoint(i) return unpack(self.points[i]) end
        function f:SetPoint(...) free(); self.points[#self.points+1]={...} end
        function f:ClearAllPoints() free(); self.points={} end
        function f:SetAllPoints() end
        function f:SetFrameStrata() end
        function f:GetFrameLevel() return self.level end
        function f:SetFrameLevel(value) free(); self.level=value end
        function f:GetScale() return self.scale end
        function f:SetScale(value) self.scale=value end
        function f:IsMouseClickEnabled() return self.mouse end
        function f:SetMouseClickEnabled(value) self.mouse=value end
        function f:IsMouseMotionEnabled() return self.mouse end
        function f:SetMouseMotionEnabled(value) self.mouse=value end
        function f:IsMouseWheelEnabled() return false end
        function f:EnableMouseWheel() end
        function f:GetScript(kind) return kind=="OnEvent" and noop or nil end
        function f:RegisterEvent(event) self.events[event]={} end
        function f:RegisterUnitEvent(event,...) self.events[event]={...} end
        function f:UnregisterEvent(event) self.events[event]=nil end
        function f:IsEventRegistered(event) if self.events[event] then return true,unpack(self.events[event]) end return false end
        if name then env[name]=f end
        return f
    end
    env.CreateFrame=function(_,name,parent) assert(not s.combat); return frame(name,parent) end
    frame("UIParent"); local ui=env.UIParent
    local player=frame("PlayerFrame",ui)
    player.scale=1.2
    player:RegisterEvent("PLAYER_ENTERING_WORLD"); player:RegisterEvent("UNIT_ENTERED_VEHICLE"); player:RegisterEvent("PLAYER_LEVEL_CHANGED")
    local main=frame(nil,player)
    s.health=frame(nil,main); s.health:RegisterUnitEvent("UNIT_HEALTH","player")
    local area=frame("PlayerFrameAlternatePowerBarArea",main); area:SetPoint("TOPLEFT",main,"TOPLEFT",0,0)
    local container=frame("PlayerBottomManagedFrameContainer",player); container:SetPoint("TOP",player,"BOTTOM",30,25)
    local pet=frame("PetFrame",container)
    local runes=frame("RuneFrame",player); runes.shown=false
    local cast=frame("PlayerCastingBarFrame",player); cast:SetPoint("TOPRIGHT",player,"BOTTOMRIGHT",-24,12)
    for _,name in ipairs({"RogueComboPointBarFrame","DruidComboPointBarFrame"}) do
        local bar=frame(name,container); bar.Setup=function(self) self:RegisterUnitEvent("UNIT_POWER_FREQUENT","player") end; bar:Setup()
    end
    if class=="DRUID" then frame("ClassNameplateBarFeralDruidFrame",env.DruidComboPointBarFrame) end
    for _,f in ipairs({area,container,pet,runes,cast}) do f.watch=true end
    env.InCombatLockdown=function() return s.combat==true end
    env.UnitClass=function() return class,class end
    env.UnitHasVehiclePlayerFrameUI=function() return false end
    env.UnitEffectiveLevel=function() return 81 end
    env.PlayerLevelText={SetText=function(_,value) s.level=value end}
    env.SetPortraitTexture=noop
    env.RegisterStateDriver=function(f,_,rule) f.driver=rule end
    env.UnregisterStateDriver=function(f) f.driver=nil end
    env.PlayerFrame_UpdateArt=function() s.health:RegisterUnitEvent("UNIT_HEALTH",s.unit or "player") end
    env.PlayerFrame_AttachCastBar=function() cast.parent=player end
    env.hooksecurefunc=function(target,method,post)
        if type(target)=="string" then target,method,post=env,target,method end
        local original=target[method]
        target[method]=function(...) original(...); post(...) end
    end
    local n={}
    for _,name in ipairs(options and options.modules or {"NativeUnit","NativePlayer"}) do t.loadModule("Integration/"..name..".lua",n,env) end
    s.native,s.n,s.frame=n.NativePlayer,n,frame
    s.secret=secret
    env.issecretvalue=function(value) return isSecret[value]==true end
    function s.issues() local list={}; s.native.Audit(noop,list); return table.concat(list,", ") end
    return s
end

t.test("janela do jogador: consultas protegidas e recusa de alteração",function()
    for _,denied in ipairs({false,true}) do
        local s=nativeScene("DRUID")
        local e,N,child=s.env,s.native,s.health
        local calls=0
        local function restricted()
            calls=calls+1
            if denied then error("EventRegistrations") end
            return secret()
        end
        child.IsEventRegistered,child.IsMouseClickEnabled=restricted,restricted
        N.Disable()
        assert(N.Active() and not e.PlayerFrame:IsVisible() and calls==0)
        local issues,unknown={},{}
        N.Audit(noop,issues,unknown)
        assert(#issues==0 and table.concat(unknown):find("UNIT_HEALTH"))
        assert(table.concat(unknown):find("IsMouseClickEnabled"))
        local fresh=nativeScene("DRUID")
        fresh.health.SetMouseClickEnabled=nil
        assert(not pcall(fresh.native.Disable) and not fresh.native.Active())
        assert(fresh.env.PlayerFrame:IsVisible() and fresh.env.RuneFrame.parent==fresh.env.PlayerFrame)
        fresh.health.SetMouseClickEnabled=function() error("recusado") end
        local reports=0
        fresh.n.DiagnosticAPI={Record=function(_,code,fault)
            equal(code,"native_unit_refused")
            assert(fault.message:find("PlayerFrame"))
            reports=reports+1
        end}
        fresh.native.Disable()
        assert(fresh.native.Active() and not fresh.env.PlayerFrame:IsVisible())
        fresh.native.Resume(); fresh.native.Disable()
        equal(reports,1)
    end
end)

t.test("janela do jogador: preserva as peças de classe e devolve por recarga",function()
    for _,class in ipairs({"DRUID","DEATHKNIGHT"}) do
        local s=nativeScene(class)
        local e,N=s.env,s.native
        local druid=class=="DRUID"
        local player,container,area=e.PlayerFrame,e.PlayerBottomManagedFrameContainer,e.PlayerFrameAlternatePowerBarArea
        local home=area.parent
        s.combat=true; N.Disable(); assert(not N.Active() and player:IsVisible())
        s.combat=false; N.Disable()
        assert(N.Active() and not player:IsVisible()); equal(s.issues(),"")
        -- Mascote, runas, segunda barra e conjuração continuam vivas, no mesmo lugar e na mesma escala, sem OnShow nem OnHide.
        equal(s.scripts,0)
        local host=N.Host()
        equal(host.driver,"[petbattle] hide; show"); equal(host.scale,1.2)
        for _,f in ipairs({container,area,e.RuneFrame,e.PlayerCastingBarFrame}) do equal(f.parent,host) end
        assert(e.PetFrame:IsVisible() and area:IsVisible() and e.PetFrame.mouse)
        equal(container.points[1][2],player); equal(container.points[1][5],25)
        -- Só Ladino e Druida trocam os pontos nativos pelos da janela.
        equal(e.DruidComboPointBarFrame:IsVisible(),not druid)
        equal(e.DruidComboPointBarFrame:IsEventRegistered("UNIT_POWER_FREQUENT"),not druid)
        -- O veículo ainda depende da raiz. O restante fica mudo.
        assert(player:IsEventRegistered("UNIT_ENTERED_VEHICLE") and not player:IsEventRegistered("PLAYER_LEVEL_CHANGED"))
        assert(not s.health:IsEventRegistered("UNIT_HEALTH"))
        if druid then
            local bar=e.DruidComboPointBarFrame
            local child=e.ClassNameplateBarFeralDruidFrame
            child:RegisterEvent("PLAYER_ENTERING_WORLD")
            bar:RegisterEvent("PLAYER_ENTERING_WORLD")
            assert(s.issues():find("PLAYER_ENTERING_WORLD"))
            N.Resume()
            assert(not bar:IsEventRegistered("PLAYER_ENTERING_WORLD"))
            assert(not child:IsEventRegistered("PLAYER_ENTERING_WORLD"))
            equal(s.issues(),"")
        end
        -- Em combate o cliente refaz o quadro no veículo: calamos de novo, sem mexer em quadros protegidos.
        s.combat=true; s.unit="vehicle"; e.PlayerFrame_UpdateArt()
        e.DruidComboPointBarFrame:Setup()
        e.PlayerFrame_AttachCastBar(); equal(e.PlayerCastingBarFrame.parent,player)
        assert(N.Active())
        s.combat=false; N.Resume(); equal(e.PlayerCastingBarFrame.parent,host); equal(s.issues(),"")
        s=nativeScene(class)
        e,N=s.env,s.native
        player,container,area=e.PlayerFrame,e.PlayerBottomManagedFrameContainer,e.PlayerFrameAlternatePowerBarArea
        home=area.parent
        s.unit="vehicle"; e.PlayerFrame_UpdateArt()
        assert(not N.Active() and player:IsVisible() and player.mouse and player.parent==e.UIParent and player.level==3)
        equal(select(2,s.health:IsEventRegistered("UNIT_HEALTH")),"vehicle")
        assert(player:IsEventRegistered("PLAYER_LEVEL_CHANGED"))
        equal(area.parent,home); equal(container.parent,player); equal(e.RuneFrame.parent,player); equal(e.PlayerCastingBarFrame.parent,player)
        assert(e.DruidComboPointBarFrame:IsVisible() and e.DruidComboPointBarFrame:IsEventRegistered("UNIT_POWER_FREQUENT"))
        N.Disable(); equal(s.issues(),""); assert(not player:IsVisible() and N.Active())
    end
end)

t.test("janela do jogador: quatro estados dos pontos carregados com cinco a sete pontos e lista protegida",function()
    local s=playerScene(1920,1080)
    local ui,e=s.player,s.r.env
    s.class={"Ladino","ROGUE"}
    local charged={2,4}
    local power=e.UnitPowerPercent
    e.GetUnitChargedPowerPoints=function(unit) equal(unit,"player"); return charged end
    e.UnitPowerPercent=function(unit,kind,raw,curve)
        if kind==4 then return curve.points[3][1]<=3/s.unit.player.points and 1 or 0 end
        return power(unit,kind,raw,curve)
    end
    ui.Layout()
    local v=ui.Surface().view
    local count=ui.Surface().root:GetWidth()
    s.combat=true
    for max=5,7 do
        s.unit.player.points=max
        s.event("UNIT_MAXPOWER","player")
        s.event("UNIT_POWER_POINT_CHARGE","player")
        s.clean()
        for i,pip in ipairs(v.pips) do
            equal(pip.off.shown,i<=max)
            equal(pip.charge.shown,i==2 or i==4)
            if i<=max then equal(pip.on.alpha,i<=3 and 1 or 0) end
        end
        equal(ui.Surface().root:GetWidth(),count)
    end
    for _,list in ipairs({secret(),{2,secret()},false}) do
        charged=list or nil
        s.event("UNIT_POWER_POINT_CHARGE","player")
        s.clean()
        for i,pip in ipairs(v.pips) do
            equal(pip.charge.shown,false)
            equal(pip.off.shown,true)
            equal(pip.on.alpha,i<=3 and 1 or 0)
        end
    end
    s.combat=false
    charged={2,4}
    for _,theme in ipairs({"neutral","quelthalas","alliance","horde","druid","hunter"}) do
        s.settings.Apply({themeAuto=false,theme=theme})
        for _,pip in ipairs(v.pips) do assert(not pip.charge.shown) end
    end
end)

t.test("texto das barras: formatos, agrupamento, posições e valores secretos em combate",function()
    local s=playerScene(3440,1440)
    local ui,e=s.player,s.r.env
    local v,root=ui.Surface().view,ui.Surface().root
    local health,power=v.health,v.power
    local before=s.box(root)
    s.health,s.percent,s.missing=secret(),secret(),secret()
    local full=e.BreakUpLargeNumbers
    e.BreakUpLargeNumbers=function(value)
        if rawequal(value,s.health) then s.formattedSecret=true end
        return full(value)
    end
    local abbreviate=e.AbbreviateNumbers
    e.AbbreviateNumbers=function(value,config)
        if rawequal(value,s.missing) then s.deficitSecret=true end
        return abbreviate(value,config)
    end
    s.combat=true
    for _,case in ipairs({{"both",true,true},{"val",true,false},{"pct",false,true},
        {"cur-max",true,false,"%s / %s"},{"cur-max-pct",true,true,"%s / %s"},{"deficit",true,false,"−%s"},{"none",false,false}}) do
        s.settings.Set("barTextPlayerHealth",case[1])
        s.clean()
        equal(health.value.shown,case[2]); equal(health.percent.shown,case[3])
        if case[4] then equal(health.value.pattern,case[4]) end
        assert(power.value.shown and power.percent.shown)
    end
    assert(s.deficitSecret)
    s.settings.Apply({barTextPlayerHealth="cur-max-pct",barTextNumbers="long",barTextPosition="center",barTextPlayerPower="none"})
    s.clean()
    assert(s.formattedSecret and isSecret[health.value.text] and not health.percent.shown and not power.value.shown)
    equal(health.value.pattern,"%s / %s   %.0f%%"); equal(health.value.justifyH,"CENTER")
    equal(health.value.arguments[2],"200.000")
    local original=e.UnitHealthMax
    e.UnitHealthMax=function() return secret() end
    s.event("UNIT_MAXHEALTH","player"); s.clean()
    assert(isSecret[health.status.maximum] and health.value.shown)
    e.UnitHealthMax=original
    for _,key in ipairs({"left","top","width","height"}) do equal(s.box(root)[key],before[key]) end
    s.unit.player.max=0
    s.settings.Set("barTextPlayerPower","val")
    assert(not power.value.shown and not power.percent.shown); equal(power.status.value,0)
    s.unit.player.max=100
    s.event("UNIT_MAXPOWER","player"); assert(power.value.shown and not power.percent.shown)
    s.dead=true; s.event("PLAYER_DEAD"); s.clean()
    assert(health.value.shown and not health.percent.shown)
end)

t.test("texto das barras: 100 por cento reserva a largura do contorno em todas as escalas",function()
    local s=playerScene(3440,1440)
    local env=s.r.env
    env.UnitPowerPercent=function() return 100 end
    for _,scale in ipairs({85,100,130}) do
        s.settings.Set("textSize",scale)
        local label=s.player.Surface().view.power.percent
        local _,size=label:GetFont()
        equal(label.text,"100%")
        assert(label:GetWidth()>=label:GetUnboundedStringWidth()+math.ceil(size*.25)+1,
            "100% sem folga para o contorno")
        s.clean()
    end
end)

t.test("texto das barras: os exemplos longos e curtos cabem nos tamanhos de referência",function()
    for _,size in ipairs({{1280,720},{1920,1080},{3440,1440}}) do
        local s=playerScene(size[1],size[2])
        local v=s.player.Surface().view
        local n=s.n
        t.loadModule("Diagnostics/SelfTestFixtures.lua",n,s.r.env)
        for _,scale in ipairs({85,100,130}) do
            s.settings.Set("textSize",scale)
            for _,format in ipairs(n.SelfTestFixtures.BarText()) do
                local sample=n.SelfTestFixtures.Player()[1]
                sample.barText=format
                sample.health={percent=94,text="184,2 mil",current=184200,maximum=196000}
                sample.power={percent=78,text="39 mil",current=39000,maximum=50000}
                s.player.UseFixture(sample); s.clean()
                for _,bar in ipairs({v.health,v.power}) do
                    assert(bar.value.shown or bar.percent.shown)
                    for _,label in ipairs({bar.value,bar.percent}) do
                        if label.shown then
                            assert(label:GetUnboundedStringWidth()<=label:GetWidth(),format.id.." texto cortado")
                        end
                    end
                end
            end
        end
    end
end)

t.unit={scene=playerScene,native=nativeScene,secret=secret,isSecret=isSecret,noop=noop}
