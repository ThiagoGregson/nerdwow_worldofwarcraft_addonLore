local t=...
local test,equal=t.test,t.equal

test("barras de status: pouso seguro evita HUD inteiro e preserva o fundo livre",function()
    local S=t.configuration.scene().n.StatusBars
    local dock=S.Dock(3440,1440,.8,20,{}, {})
    local bottom=dock.bottom
    assert(S.Place(dock,1440,{})); assert(math.abs(dock.bottom-bottom)<1e-6)
    local obstacles={{name="ação",left=1200,right=2100,top=1270,bottom=1430},
        {name="bolsas",left=3100,right=3440,top=1340,bottom=1440},
        {name="segunda fila",left=1300,right=1900,top=1210,bottom=1280}}
    equal(S.Place(dock,1440,obstacles),nil)
    equal(dock.bottom,bottom); assert(#S.Intersections(dock,obstacles)>0)
    equal(S.Place(S.Dock(3440,1440,.8,20,{},nil),1440,{{left=0,right=3440,top=0,bottom=1440}}),nil)
end)

test("barras de status: descanso, limite, paragão e progresso da sessão",function()
    local S=t.configuration.scene().n.StatusBars
    local xp=S.Experience(80,100,40,40,1,"Descansado",2)
    equal(xp.forecast,100); equal(xp.rest,40); equal(xp.rested,true)
    equal(S.Experience(10,0,40),nil)
    local value,maximum=S.Paragon(12300,10000,true); equal(value,10000); equal(maximum,10000)
    value=S.Paragon(12300,10000,false); equal(value,2300)
    equal(S.Paragon(0,0,true),nil)
    local session=S.Session(0)
    session.XP(xp)
    equal(session.XP(S.Experience(15,120,41)),35)
    session.XP(nil,42)
    local total,rate=session.Rate(1800); equal(total,140); equal(rate,280)
    for _,row in ipairs({{id=1,kind="renown",rank=14,absolute=32000},{id=1,kind="renown",rank=15,absolute=34900},
        {id=1,kind="paragon",absolute=500},{id=1,kind="paragon",absolute=1400}}) do session.Reputation(row) end
    total,rate=session.Rate(1800,1); equal(total,3800); equal(rate,7600)
    local one=S.Dock(1920,1080,.8,20,true,false)
    local both=S.Dock(1920,1080,.8,20,true,true)
    assert(math.abs(both.extent-one.extent-both.row-both.seam)<1e-6)
    equal(S.Dock(1920,1080,.8,20,false,false),nil)
end)

test("barras de status: desliga apenas as nativas substituídas e restaura seus eventos e entradas",function()
    local sim=t.configuration.scene()
    local env,n=sim.r.env,sim.n
    env._G,env.rawget=env,rawget
    local function native(shown)
        local f={shown=shown,mouse=true,click=false,motion=true,wheel=true,events={CVAR_UPDATE=true}}
        function f:IsShown() return self.shown end
        function f:Show() self.shown=true end
        function f:Hide() self.shown=false end
        function f:IsMouseEnabled() return self.mouse end
        function f:EnableMouse(on) self.mouse=on; self.motion=on; self.click=on end
        function f:IsMouseClickEnabled() return self.click end
        function f:SetMouseClickEnabled(on) self.click=on end
        function f:IsMouseMotionEnabled() return self.motion end
        function f:SetMouseMotionEnabled(on) self.motion=on end
        function f:IsMouseWheelEnabled() return self.wheel end
        function f:EnableMouseWheel(on) self.wheel=on end
        function f:IsEventRegistered(event) return self.events[event] end
        function f:RegisterEvent(event) self.events[event]=true end
        function f:UnregisterEvent(event) self.events[event]=nil end
        return f
    end
    local xp,rep,honor=native(true),native(false),native(false)
    local main,secondary=native(true),native(false)
    main.bars={xp,rep,honor}; secondary.bars={native(false),native(false),native(false)}
    main.selected=xp
    function main:GetShownBar() return self.selected end
    function secondary:GetShownBar() end
    env.MainStatusTrackingBarContainer=main
    env.SecondaryStatusTrackingBarContainer=secondary
    env.StatusTrackingBarInfo={BarsEnum={Experience=1,Reputation=2,Honor=3}}
    env.hooksecurefunc=false
    t.loadModule("Integration/NativeStatusBars.lua",n,env)
    local N=n.NativeStatusBars
    N.Sync(true,false)
    equal(main.shown,false); equal(xp.wheel,false); equal(xp.events.CVAR_UPDATE,nil); equal(rep.wheel,true)
    main.selected=honor
    N.Sync(true,false)
    equal(main.shown,true); equal(honor.wheel,true); equal(xp.events.CVAR_UPDATE,nil)
    sim.combat=true
    N.Sync(false,true); equal(xp.events.CVAR_UPDATE,nil)
    sim.combat=false; N.Sync(false,true)
    equal(xp.events.CVAR_UPDATE,true); equal(xp.motion,true); equal(xp.click,false); equal(rep.events.CVAR_UPDATE,nil)
    N.Sync(false,false); equal(rep.events.CVAR_UPDATE,true); equal(next(N.Targets()),nil)
    -- Método ausente é detectado antes de mudar qualquer quadro.
    local click=xp.SetMouseClickEnabled
    xp.SetMouseClickEnabled=nil
    local ok=pcall(N.Sync,true,false)
    equal(ok,false); equal(next(N.Targets()),nil); equal(xp.events.CVAR_UPDATE,true); equal(xp.wheel,true)
    xp.SetMouseClickEnabled=click
    -- A falha acontece depois de EnableMouse; a compensação recupera a entrada anterior.
    local wheel=xp.EnableMouseWheel
    xp.EnableMouseWheel=function(self,on)
        xp.EnableMouseWheel=wheel
        error("falha de roda")
    end
    ok=pcall(N.Sync,true,false)
    equal(ok,false); equal(next(N.Targets()),nil); equal(xp.motion,true); equal(xp.click,false); equal(xp.wheel,true)
    equal(xp.events.CVAR_UPDATE,true); equal(main.shown,true)
    N.Sync(true,false)
    xp.EnableMouseWheel=function(self,on)
        xp.EnableMouseWheel=wheel
        error("falha ao devolver roda")
    end
    ok=pcall(N.Sync,false,false)
    equal(ok,false); assert(N.Targets()[xp]); equal(xp.motion,false); equal(xp.wheel,false)
    equal(xp.events.CVAR_UPDATE,nil)
    N.Sync(false,false)
    equal(next(N.Targets()),nil); equal(xp.motion,true); equal(xp.wheel,true); equal(xp.events.CVAR_UPDATE,true)
    for _,selected in ipairs({xp,rep,honor,xp,rep}) do
        main.selected=selected
        xp.shown=selected==xp; rep.shown=selected==rep; honor.shown=selected==honor
        main.shown=true
        N.Sync(true,true)
        equal(main.shown,selected==honor); equal(honor.wheel,true)
        N.Sync(false,false)
        equal(main.shown,true); equal(xp.shown,selected==xp); equal(rep.shown,selected==rep)
        equal(xp.click,false); equal(xp.motion,true); equal(rep.wheel,true)
        equal(next(N.Targets()),nil)
    end
    -- Novo carregamento do módulo, com reputação no segundo contêiner e honra no primeiro.
    main.selected=honor; main.shown=true; honor.shown=true; rep.shown=false
    local secondRep=secondary.bars[2]
    secondary.selected=secondRep; secondary.shown=true; secondRep.shown=true
    function secondary:GetShownBar() return self.selected end
    t.loadModule("Integration/NativeStatusBars.lua",n,env)
    N=n.NativeStatusBars
    N.Sync(true,true)
    equal(main.shown,true); equal(secondary.shown,false); equal(secondRep.wheel,false)
    N.Sync(false,false)
    equal(main.shown,true); equal(secondary.shown,true); equal(secondRep.shown,true)
    equal(secondRep.wheel,true); equal(secondRep.events.CVAR_UPDATE,true); equal(next(N.Targets()),nil)
end)

test("barras de status: APIs públicas de Renome, paragão, conta e experiência bloqueada",function()
    local sim=t.configuration.scene()
    local n,env=sim.n,sim.r.env
    local capped,pending,disabled=false,true,false
    env.UnitXP=function() return 100 end
    env.UnitXPMax=function() return 250 end
    env.UnitLevel=function() return 42 end
    env.IsXPUserDisabled=function() return disabled end
    env.C_Reputation={
        GetWatchedFactionData=function() return {factionID=2590,name="Conselho de Dornogal",reaction=5} end,
        IsMajorFaction=function() return true end,
        IsFactionParagonForCurrentPlayer=function() return true end,
        IsAccountWideReputation=function() return true end,
        GetFactionParagonInfo=function() return 12300,10000,77,pending,false end,
    }
    env.C_MajorFactions={
        HasMaximumRenown=function() return capped end,
        GetMajorFactionData=function() return {renownLevel=14,renownReputationEarned=1700,renownLevelThreshold=2500,textureKit="storm"} end,
        GetTotalReputationForRenownLevel=function() return 30000 end,
    }
    t.loadModule("Integration/StatusBarData.lua",n,env)
    local data=n.StatusBarData
    equal(data.XP().value,100); disabled=true; equal(data.XP(),nil)
    local r=data.Reputation()
    equal(r.kind,"renown"); equal(r.absolute,31700); equal(r.account,true); equal(r.atlas,"majorfactions_icons_storm512")
    capped=true
    r=data.Reputation(); equal(r.kind,"paragon"); equal(r.reward,true); equal(r.value,10000)
    pending=false
    r=data.Reputation(); equal(r.reward,false); equal(r.value,2300)
end)

test("barras de status: opções da página Personagem e composição nos três tamanhos",function()
    local sim=t.configuration.scene(true)
    local env,n=sim.r.env,sim.n
    env._G,env.rawget=env,rawget
    env.GetTime=function() return sim.r.now end
    env.UnitXP=function() return 100 end
    env.UnitXPMax=function() return 250 end
    env.UnitLevel=function() return 42 end
    -- O HUD real é apenas lido, mesmo quando não oferece métodos para alterar sua âncora.
    local nativeActionBar={IsVisible=function() return true end,GetEffectiveAlpha=function() return 1 end,
        GetEffectiveScale=function() return env.UIParent:GetEffectiveScale() end,
        GetRect=function() return 500,0,600,100 end}
    n.Wow.ReadLocation=function() end
    for _,file in ipairs({"StatusBarData","NativeStatusBars","StatusBars"}) do t.loadModule("Integration/"..file..".lua",n,env) end
    local callbacks={}
    env.EventRegistry={RegisterCallback=function(_,event,fn) callbacks[event]=fn end}
    local edit=false
    env.EditModeManagerFrame={IsEditModeActive=function() return edit end}
    local ui=n.StatusBarsUI
    ui.Initialize(sim.settings)
    local events=sim.r.frames[#sim.r.frames]
    events:GetScript("OnEvent")(events,"PLAYER_ENTERING_WORLD")
    sim.r.advance(.3)
    equal(sim.settings.Read("statusXP"),false); equal(sim.settings.Read("statusRep"),false); equal(ui.Surface().root,nil)
    sim.open(); sim.select("Personagem")
    assert(sim.region("Barra de experiência")); assert(sim.region("Barra de reputação"))
    n.ConfigurationUI.Close()
    for _,size in ipairs({85,100,130}) do
        sim.settings.Set("textSize",size)
        for _,sample in ipairs(n.SelfTestFixtures.StatusBars()) do
            ui.UseFixture(sample); sim.r.advance(.2)
            local s=ui.Surface()
            assert(s.root and s.root:IsShown(),sample.id.." "..t.serialize(sim.records))
            equal(s.root:GetScript("OnUpdate"),nil)
            equal(s.dock~=nil,sample.xp~=nil or sample.rep~=nil)
            if s.dock then equal(#n.StatusBars.Intersections(s.dock,ui.Obstacles()),0) end
            if sample.xp then
                equal(s.xp.progress.maximum,sample.xp.max)
                equal(s.xp.tick:IsShown(),sample.xp.forecast~=nil)
                equal(s.xp.gain:IsShown(),sample.gain~=nil and sample.gain.to>sample.gain.from)
                equal(s.xp.highlight:IsShown(),sample.gain~=nil and sample.gain.flash==true)
                equal(s.banner:IsShown(),sample.notice~=nil)
            end
            if sample.rep then equal(s.rep.progress:GetValue(),sample.rep.value) end
        end
    end
    ui.UseFixture(nil)
    equal(ui.Surface().root:IsShown(),false)
    local secret={}
    env.issecretvalue=function(v) return v==secret end
    local function forbiddenTraversal() error("não descer pelo HUD") end
    nativeActionBar.GetChildren,nativeActionBar.GetRegions=forbiddenTraversal,forbiddenTraversal
    env.ChatFrame1={IsVisible=function() return true end,GetEffectiveAlpha=function() return secret end,
        GetEffectiveScale=nativeActionBar.GetEffectiveScale,GetRect=forbiddenTraversal}
    env.BagsBar={IsVisible=function() return true end,GetEffectiveAlpha=function() return 1 end,
        GetEffectiveScale=nativeActionBar.GetEffectiveScale,GetRect=function() return 10,secret,100,100 end}
    equal(#ui.Obstacles(),0)
    env.ChatFrame1,env.BagsBar=nil,nil
    local warnings={}
    local originalPrint=n.Wow.Print
    n.Wow.Print=function(message) warnings[#warnings+1]=message end
    env.MainActionBar=nativeActionBar
    sim.settings.Set("statusXP",true)
    local suspended=assert(ui.Suspension())
    assert(suspended.warning:find(tostring(suspended.pixels).." px",1,true))
    assert(suspended.warning:find("Bloqueando: Barra de ações 1",1,true))
    equal(ui.Surface().dock,nil); equal(ui.Surface().root:IsShown(),false); equal(next(n.NativeStatusBars.Targets()),nil)
    equal(#warnings,1)
    sim.open(); sim.select("Personagem"); assert(sim.region("Suspensa: falta espaço no fundo da tela")); n.ConfigurationUI.Close()
    events:GetScript("OnEvent")(events,"DISPLAY_SIZE_CHANGED"); sim.r.advance(.2); equal(#warnings,1)
    env.MainActionBar=nil; events:GetScript("OnEvent")(events,"DISPLAY_SIZE_CHANGED"); sim.r.advance(.2)
    equal(ui.Suspension(),nil); assert(ui.Surface().dock); equal(#warnings,1)
    env.MainActionBar=nativeActionBar; events:GetScript("OnEvent")(events,"DISPLAY_SIZE_CHANGED"); sim.r.advance(.2)
    assert(ui.Suspension()); equal(sim.settings.Read("statusXP"),true); equal(#warnings,1)
    env.MainActionBar=nil; events:GetScript("OnEvent")(events,"DISPLAY_SIZE_CHANGED"); sim.r.advance(.2)
    equal(ui.Suspension(),nil); assert(ui.Surface().dock)
    local dock=ui.Dock()
    edit=true; callbacks["EditMode.Enter"](); sim.r.advance(.2)
    local preview=assert(ui.Surface().preview,t.serialize(sim.records))
    assert(preview:IsShown() and not preview.mouse and not ui.Dock())
    equal(preview:GetHeight(),dock.extent); equal(preview:GetWidth(),dock.right-dock.left)
    assert(preview.fill.tint[2]>preview.fill.tint[1])
    env.MainActionBar=nativeActionBar
    preview:GetScript("OnUpdate")(preview,.12)
    assert(preview.fill.tint[1]>preview.fill.tint[2])
    env.ChatFrame1,env.MicroMenuContainer=nativeActionBar,nativeActionBar
    env.MainActionBar=nil
    preview:GetScript("OnUpdate")(preview,.12)
    assert(preview.label:GetText():find("Bloqueando: Bate-papo, Microbotões",1,true))
    equal(#preview.outlines,2)
    for _,edge in ipairs(preview.outlines[2]) do assert(edge:IsShown() and edge.tint[1]>edge.tint[2]) end
    env.ChatFrame1,env.MicroMenuContainer=nil,nil
    preview:GetScript("OnUpdate")(preview,.12)
    assert(preview.fill.tint[2]>preview.fill.tint[1])
    for _,edge in ipairs(preview.outlines[1]) do assert(not edge:IsShown()) end
    sim.settings.Set("statusXP",false)
    assert(not preview:IsShown() and not preview:GetScript("OnUpdate"))
    sim.settings.Set("statusXP",true)
    assert(preview:IsShown())
    edit=false; callbacks["EditMode.Exit"]()
    assert(not preview:IsShown() and not preview:GetScript("OnUpdate"))
    sim.r.advance(.2); assert(ui.Dock()); equal(#warnings,1)
    n.Wow.Print=originalPrint
    equal(ui.Surface().xp.progress:GetValue(),100)
    env.UnitXP=function() return 150 end
    events:GetScript("OnEvent")(events,"PLAYER_XP_UPDATE","player")
    sim.r.advance(.1)
    local s=ui.Surface()
    assert(s.root:GetScript("OnUpdate"))
    sim.r.advance(2)
    if s.root:GetScript("OnUpdate") then s.root:GetScript("OnUpdate")(s.root,2) end
    equal(s.xp.progress:GetValue(),150); equal(s.root:GetScript("OnUpdate"),nil)
end)
