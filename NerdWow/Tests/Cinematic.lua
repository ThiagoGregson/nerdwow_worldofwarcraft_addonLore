local t=...
local test,equal=t.test,t.equal
local function clone(value) return t.roundtrip(value) end
local function near(a,b) assert(math.abs(a-b)<.00001,tostring(a).." ~= "..tostring(b)) end
local original={test_cameraTargetFocusInteractEnable="0",test_cameraTargetFocusInteractStrengthPitch="0.42",
    test_cameraTargetFocusInteractStrengthYaw="0.67",test_cameraOverShoulder="-0.8",test_cameraHeadMovementStrength="0.25",
    CameraKeepCharacterCentered="1",CameraReduceUnexpectedMovement="1"}
local OWNER="Player-1-ABCDEF"
-- previous: contador da sessão anterior guardado nas Configurações (a integração abre a sessão previous+1).
local function fixture(namespace,preferences,previous)
    local n=namespace or t.core()
    local s={n=n,vars=clone(original),zoom=18.75,originalZoom=18.75,frames={},records={},now=0,calls={},counter=previous or 0,
        prefs={dialogEnabled=true,cameraEnabled=true,cameraIntensity=3,hideGameUI=true},
        guid="Creature-0-1-2-3-777-000001",owner=OWNER,modelHeight=2.1,modelAt=0,modelRequests=0,visible=true,secret={}}
    local env=setmetatable({},{__index=_G}); env._G=env
    env.issecretvalue=function(value) return value==s.secret end
    env.GetServerTime=function() return 1795200000 end
    env.C_AddOns={GetAddOnMetadata=function() return "0.18.0" end}
    local function frame(name,native)
        local f={name=name,alpha=1,shown=true,scripts={},native=native,protected=native,history={}}
        function f:GetAlpha() if s.secretAlpha==self then return s.secret end; return self.alpha end
        function f:SetAlpha(value)
            assert(type(value)=="number" and value>=0 and value<=1)
            if s.failAlpha==self then error("original_alpha_error") end
            self.alpha=value; self.history[#self.history+1]=value
        end
        function f:IsForbidden() return self.forbidden==true end
        function f:IsProtected() return self.protected==true end
        function f:IsShown() return self.shown end
        function f:SetShown(value) assert(not self.native,"Show/Hide nativo proibido"); self.shown=value end
        function f:Hide() self:SetShown(false) end
        function f:SetSize() end
        function f:ClearAllPoints() self.points={} end
        function f:SetPoint(...) self.points=self.points or {}; self.points[#self.points+1]={...} end
        function f:SetAllPoints(target) self.points={{"TOPLEFT",target,"TOPLEFT",0,0},{"BOTTOMRIGHT",target,"BOTTOMRIGHT",0,0}} end
        function f:GetHeight() return 720 end
        function f:GetWidth() return 1280 end
        function f:GetEffectiveScale() return 1 end
        function f:SetFrameStrata(strata) self.strata=strata end
        function f:EnableMouse(enabled) assert(not self.native,"mouse nativo proibido"); self.mouse=enabled end
        function f:SetScript(name,callback) assert(not self.native,"script nativo proibido"); self.scripts[name]=callback end
        function f:CreateActor()
            local actor={}
            function actor:SetModelByUnit(unit) equal(unit,"npc"); s.modelRequests=s.modelRequests+1; return not s.noModel end
            function actor:GetActiveBoundingBox()
                if s.noModel or s.now<s.modelAt then return nil end
                return -.5,-.4,0,.5,.4,s.modelHeight
            end
            function actor:ClearModel() end
            return actor
        end
        return f
    end
    env.UIParent=frame("UIParent",true)
    env.WorldFrame=frame("WorldFrame",true); env.StaticPopup1=frame("StaticPopup1",true)
    env.AlertFrame=frame("AlertFrame",true); env.NamePlateDriverFrame=frame("NamePlateDriverFrame",true)
    env.NerdWowTestFrame=frame("NerdWowTestFrame",false)
    for _,name in ipairs({"MainActionBar","MainMenuBar","MicroMenu","MinimapCluster","ObjectiveTrackerFrame","ChatFrame1","ChatFrame1Tab","PlayerFrame"}) do
        env[name]=frame(name,true); env[name].alpha=.73
    end
    env.InCombatLockdown=function() return s.combat==true end
    env.UnitInVehicle=function() return s.vehicle==true end
    env.UnitHasVehicleUI=function() return s.vehicle==true end
    env.UnitOnTaxi=function() return s.taxi==true end
    env.UnitExists=function(unit) equal(unit,"npc"); return s.guid~=nil end
    env.UnitIsVisible=function(unit) equal(unit,"npc"); return s.visible end
    env.UnitGUID=function(unit) return unit=="player" and s.owner or s.guid end
    env.GetCameraZoom=function() return s.zoom end
    -- Sem registro gravado, a câmera só pode voltar em direção ao original (fechamento e recuperação apagam o
    -- registro do disco antes da volta); afastar-se exige o registro.
    local function toward(current,value,target) return math.abs(value-target)<=math.abs(current-target)+1e-9 end
    local function move(diff)
        assert(s.store or toward(s.zoom,s.zoom+diff,s.originalZoom),"câmera mudou antes de guardar recuperação")
        s.calls[#s.calls+1]={zoom=s.zoom+diff}; s.zoom=s.zoom+diff
    end
    env.CameraZoomIn=function(distance) move(-distance) end
    env.CameraZoomOut=function(distance) move(distance) end
    env.C_CVar={GetCVar=function(name) return s.vars[name] end,
        GetCVarInfo=function(name) return s.vars[name],"1",false,false,s.locked==name,s.secure==name,s.readOnly==name end,
        SetCVar=function(name,value)
            assert(original[name],"CVar fora da lista explícita")
            assert(s.store or toward(tonumber(s.vars[name]),tonumber(value),tonumber(original[name])),"CVar mudou antes de guardar recuperação")
            s.calls[#s.calls+1]={name=name,value=value}
            if s.refused==name then return false end
            s.vars[name]=value; return true
        end}
    env.CreateFrame=function(kind,name,parent)
        assert(kind=="Frame" or kind=="ModelScene"); equal(name,nil); equal(parent,env.UIParent)
        local f=frame(kind,false); s.frames[#s.frames+1]=f; return f
    end
    n.database={ReadCinematicRecovery=function() return s.store end,
        BindCinematicRecovery=function(value) if s.failSave then error("original_save_error") end; s.store=value end,
        BeginCinematicSession=function() local before=s.counter; s.counter=before+1; return before,s.counter end}
    if not n.Text then t.loadModule("Locales/ptBR.lua",n,env) end
    t.loadModule("Integration/Diagnostics.lua",n,env)
    n.DiagnosticAPI.Bind(function(entry) s.records[#s.records+1]=entry end)
    t.loadModule("Integration/NativeBags.lua",n,env)
    t.loadModule("Integration/Cinematic.lua",n,env)
    s.ui=n.CinematicIntegration.New({Preferences=preferences or function() return clone(s.prefs) end})
    s.env=env
    function s.tick(duration)
        local steps=math.max(1,math.ceil(duration/.025))
        for _=1,steps do
            s.now=s.now+duration/steps
            for _,f in ipairs(s.frames) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f,duration/steps) end end
        end
    end
    function s.enter() s.ui.Enter({npc={creatureID=777}}) end
    function s.restored()
        equal(s.store,nil); near(s.zoom,s.originalZoom)
        for name,value in pairs(original) do near(tonumber(s.vars[name]),tonumber(value)) end
        for _,name in ipairs({"MainActionBar","MainMenuBar","MicroMenu","MinimapCluster","ObjectiveTrackerFrame","ChatFrame1","ChatFrame1Tab","PlayerFrame"}) do near(env[name].alpha,.73) end
        equal(env.UIParent.alpha,1); equal(env.WorldFrame.alpha,1); equal(env.StaticPopup1.alpha,1)
        equal(env.AlertFrame.alpha,1); equal(env.NerdWowTestFrame.alpha,1); equal(env.NamePlateDriverFrame.alpha,1)
        for _,f in ipairs(s.frames) do if f.mouse then equal(f.shown,false) end end
    end
    return s
end
local function flow(moment)
    local s=fixture(); local n=s.n; local native=t.surfaces.platform(n)
    local state={enabled=true,typing=true,visible=false,queued={},source=t.parchment.source(moment or "OFFER")}
    state.source.npc.creatureID=777
    local view={Hide=function() state.visible=false end,Transition=function() state.visible=true end,
        Complete=function() state.typing=false end,IsTyping=function() return state.typing end,Selection=function() end}
    function view.Show(model)
        state.model=model; state.visible=true
        if state.wait then return false,"font_pending" end
        return true
    end
    view.Refresh=view.Show
    native.api.Defer=function(callback,delay) if delay~=2 then state.queued[#state.queued+1]=callback end; return true end
    native.api.QuestAction=function(_,key,selected,retained)
        assert(native.api.CanPresent(retained)); state.action=key; state.selected=selected
    end
    state.controller=n.ConversationController.New({GetModel=function() return state.source end,
        IsEnabled=function() return state.enabled end,GetPreferences=function() return s.prefs end,
        Prepare=function(model)
            if not model.quest then return n.Conversation.Build(model) end
            return n.QuestPresentation.Build(model,{questID=model.quest.id,autoAccept=false,canComplete=true,choiceCount=2})
        end,
        View={New=function(callbacks) state.callbacks=callbacks; return view end},Platform=native.api,Effects=s.ui,
        Report=function() state.reports=(state.reports or 0)+1 end})
    function state.flush() local q=state.queued; state.queued={}; for _,fn in ipairs(q) do fn() end end
    state.native=native; state.effects=s
    return state
end

test("câmera registra campos declarativos e livro ativo preserva Personagem em breve",function()
    local n=t.core(); local h,root,issues=n.Settings.Open({schemaVersion=1,minimapAngle=39,extension=true})
    equal(#issues,0); equal(root.cameraEnabled,true); equal(root.hideGameUI,true); equal(root.cameraIntensity,3)
    for i=1,5 do assert(h.Set("cameraIntensity",i)) end
    for _,i in ipairs({0,6,1.5,"3",false}) do equal(h.Set("cameraIntensity",i),nil) end
    local book=n.ConfigurationBook.New({Registry=n.ConfigurationCatalog,Settings=h})
    book.Select("camera"); local snapshot=book.Snapshot(); assert(not snapshot.header.soon)
    for _,spec in ipairs(snapshot.options) do equal(spec.enabled,true); assert(spec.field) end
    h.Set("cameraEnabled",false); h.Set("hideGameUI",false)
    root.cinematicRecovery={keep=true}; h.Reset(n.ConfigurationCatalog.Fields())
    equal(root.cameraIntensity,3); equal(root.cameraEnabled,true); equal(root.hideGameUI,true)
    equal(root.minimapAngle,39); equal(root.cinematicRecovery.keep,true)
end)

test("intensidade aproxima progressivamente pela altura sem primeira pessoa ou afastamento",function()
    local n=t.core()
    for _,height in ipairs({.8,2.1,5,12}) do
        local before=100
        for i=1,5 do local zoom=n.Cinematic.Target(i,height,18); assert(zoom<=before and zoom<=18 and zoom>=1.2); before=zoom end
    end
    for _,height in ipairs({0,-1,math.huge,0/0,21}) do equal(n.Cinematic.Target(3,height,18),nil) end
end)

test("política pura exige dados seguros explícitos antes de permitir efeitos",function()
    local n=t.core(); local p={dialogEnabled=true,cameraEnabled=true,cameraIntensity=3,hideGameUI=true}
    local context={creature=true,hasUI=true}
    equal(n.Cinematic.Plan(p,context).camera,false); equal(n.Cinematic.Plan(p,context).hide,false)
    context.combat=false; context.vehicle=false; context.taxi=false; context.cinematic=false
    equal(n.Cinematic.Plan(p,context).camera,true); equal(n.Cinematic.Plan(p,context).hide,true)
end)

test("snapshot completo antecede setters e saída restaura valores não padrão sem tocar alertas",function()
    local s=fixture(); s.enter(); equal(s.store.version,2); equal(s.store.session,1); equal(s.store.characterKey,OWNER)
    equal(s.store.zoom,18.75); equal(t.serialize(s.store.cvars),t.serialize(original)); s.tick(1)
    assert(s.zoom<18.75); equal(s.env.MainMenuBar.alpha,0); equal(s.env.MinimapCluster.alpha,0)
    equal(s.env.MainActionBar.alpha,0); equal(s.env.MicroMenu.alpha,0); equal(s.env.ChatFrame1Tab.alpha,0)
    equal(s.env.UIParent.alpha,1); equal(s.env.AlertFrame.alpha,1)
    s.ui.Leave(); s.tick(1); s.restored(); equal(#s.records,0)
end)

test("retorno no meio da transição parte do estado atual e não deixa atualização presa",function()
    local s=fixture(); s.enter(); s.tick(.13); assert(s.env.MainMenuBar.alpha>0 and s.env.MainMenuBar.alpha<.73)
    local alpha=s.env.MainMenuBar.alpha; s.ui.Leave(); near(s.env.MainMenuBar.alpha,alpha)
    s.tick(.1); assert(s.env.MainMenuBar.alpha>alpha); s.tick(1); s.restored()
    for _,f in ipairs(s.frames) do equal(f.scripts.OnUpdate,nil) end
end)

test("modelo tardio inicia câmera uma vez e nunca faz o HUD piscar de volta",function()
    local s=fixture(); s.modelAt=.5; s.enter(); equal(s.store,nil); s.tick(.3); equal(s.env.MainMenuBar.alpha,0)
    s.tick(.3); assert(s.store); equal(s.env.MainMenuBar.alpha,0); equal(s.modelRequests,1)
    s.tick(1); s.ui.Leave(true); s.restored()
end)

test("objetos itens sem NPC modelo invisível ou ausente não alteram câmera",function()
    for _,kind in ipairs({"object","item","invisible","model"}) do
        local s=fixture()
        if kind=="object" then s.guid="GameObject-0-1-2-3-777-000001"
        elseif kind=="item" then s.guid=nil
        elseif kind=="invisible" then s.visible=false
        else s.noModel=true end
        s.enter(); s.tick(2); equal(#s.calls,0); equal(s.store,nil)
        s.ui.Leave(true); s.restored()
    end
end)

test("veículo táxi combate e cinematics preservam câmera e controles na abertura",function()
    for _,kind in ipairs({"vehicle","taxi","combat","cinematic"}) do
        local s=fixture()
        if kind=="cinematic" then s.env.CinematicFrame={IsShown=function() return true end} else s[kind]=true end
        s.enter(); s.tick(2); equal(#s.calls,0); s.restored()
    end
end)

test("opções desligadas e cinema desligado impedem seus efeitos independentemente",function()
    for _,key in ipairs({"cameraEnabled","hideGameUI","dialogEnabled"}) do
        local s=fixture(); s.prefs[key]=false; s.enter(); s.tick(1)
        if key=="cameraEnabled" or key=="dialogEnabled" then equal(#s.calls,0) end
        if key=="hideGameUI" or key=="dialogEnabled" then near(s.env.MainMenuBar.alpha,.73) end
        s.ui.Leave(true); s.restored()
    end
end)

test("preferências permanecem congeladas até a próxima abertura e modos não reiniciam efeitos",function()
    local s=fixture(); s.enter(); s.tick(.3); local snapshot=t.serialize(s.store); local calls=#s.calls
    s.prefs.cameraIntensity=5; s.prefs.cameraEnabled=false; s.prefs.hideGameUI=false
    s.ui.Enter({npc={creatureID=777},moment="COMPLETE"}); equal(t.serialize(s.store),snapshot); equal(#s.calls,calls)
    s.tick(1); equal(s.env.MainMenuBar.alpha,0); near(s.zoom,2.1*1.75)
    s.ui.Leave(); s.tick(1); s.enter(); s.tick(1); s.restored()
end)

test("combate durante entrada ou saída restaura tudo e não reaplica na mesma sessão",function()
    for _,when in ipairs({.1,1}) do for _,leaving in ipairs({false,true}) do
        local s=fixture(); s.enter(); s.tick(when); if leaving then s.ui.Leave(); s.tick(.1) end
        s.ui.Handle("PLAYER_REGEN_DISABLED"); s.combat=true; s.restored()
        s.combat=false; s.ui.Handle("PLAYER_REGEN_ENABLED"); s.tick(1); s.restored()
    end end
end)

-- Queda ou recarga com a conversa aberta: a sessão seguinte (contador anterior = sessão do registro) recebe o zoom e
-- as CVars guardados uma única vez, e o registro sai do disco antes de qualquer setter.
local function crashed(s,previous)
    local next=fixture(nil,nil,previous or s.counter)
    next.store=clone(s.store); next.vars=clone(s.vars); next.zoom=s.zoom
    return next
end

test("conversa normal apaga o registro ao fechar, antes do fim da volta",function()
    local s=fixture(); s.enter(); s.tick(1)
    assert(s.store); equal(s.store.session,1); equal(s.counter,1)
    s.ui.Leave(); equal(s.store,nil); assert(s.ui.RecoveryPending())
    s.tick(1); s.restored(); equal(s.ui.RecoveryPending(),false); equal(#s.records,0)
end)

test("queda no meio da conversa recupera câmera uma vez na entrada seguinte e apaga o registro",function()
    local s=fixture(); s.enter(); s.tick(1)
    local next=crashed(s); local before=#next.calls
    next.ui.Handle("PLAYER_ENTERING_WORLD"); next.tick(1)
    next.restored(); equal(#next.records,0); assert(#next.calls>before)
    local applied=#next.calls
    next.zoom=7; next.ui.Handle("PLAYER_ENTERING_WORLD"); next.ui.Handle("PLAYER_REGEN_ENABLED"); next.ui.Recover()
    equal(#next.calls,applied); equal(next.zoom,7)
end)

test("registro de outra versão, outro personagem ou sessão antiga é descartado sem tocar na câmera",function()
    local s=fixture(); s.enter(); s.tick(1)
    for _,kind in ipairs({"other","v1","future","stale","current","unknown","invalid","secret"}) do
        local next=crashed(s)
        if kind=="other" then next.store.characterKey="Player-2-OTHER"
        elseif kind=="v1" then next.store.version=1; next.store.session=nil
        elseif kind=="future" then next.store.version=3
        elseif kind=="stale" then next=crashed(s,s.counter+3)
        elseif kind=="current" then next=crashed(s,s.counter-1)
        elseif kind=="unknown" then next.store.cvars.UnitNameNPC="0"
        elseif kind=="invalid" then next.store.zoom=-1
        else next.store.cvars.test_cameraOverShoulder=next.secret end
        local zoom=next.zoom
        next.ui.Handle("PLAYER_ENTERING_WORLD"); next.ui.Handle("PLAYER_ENTERING_WORLD"); next.tick(1)
        equal(next.store,nil); equal(#next.calls,0); equal(next.zoom,zoom)
        local invalid=kind=="unknown" or kind=="invalid" or kind=="secret"
        equal(#next.records,invalid and 1 or 0)
    end
    s.ui.Leave(true); s.restored()
end)

test("migração apaga o registro preso da 0.46.0 sem mexer na câmera do personagem",function()
    local s=fixture(nil,nil,41); s.owner="Player-9999-0000CAFE"
    s.store={version=1,characterKey="Player-9999-0000CAFE",zoom=3.999998807907105,cvars={
        test_cameraTargetFocusInteractEnable="0",test_cameraTargetFocusInteractStrengthPitch="0.750000",
        CameraReduceUnexpectedMovement="0",CameraKeepCharacterCentered="1",test_cameraHeadMovementStrength="0.000000",
        test_cameraOverShoulder="0.000000",test_cameraTargetFocusInteractStrengthYaw="1.000000"}}
    s.ui.Handle("PLAYER_ENTERING_WORLD"); s.tick(2)
    equal(s.store,nil); equal(#s.calls,0); equal(s.zoom,18.75); equal(#s.records,0)
    s.ui.Handle("PLAYER_REGEN_ENABLED"); s.ui.Handle("PLAYER_ENTERING_WORLD"); equal(#s.calls,0)
    s.enter(); s.tick(1); equal(s.store.version,2); equal(s.store.session,42); s.ui.Leave(true); s.restored()
end)

test("volta conferida pelas CVars: zoom interpolado ou bloqueado não prende o registro",function()
    local s=fixture(); s.enter(); s.tick(1)
    s.env.CameraZoomOut=function() end
    s.ui.Leave(true); equal(s.store,nil); assert(s.ui.Restored())
    for name,value in pairs(original) do near(tonumber(s.vars[name]),tonumber(value)) end
end)

test("CVar bloqueada segura ou readonly impede transação sem mutação parcial",function()
    for _,field in ipairs({"locked","secure","readOnly"}) do
        local s=fixture(); s[field]="test_cameraOverShoulder"; s.enter(); s.tick(1)
        equal(#s.calls,0); equal(s.store,nil); equal(#s.records,1)
        s.ui.Leave(true); s.restored()
    end
end)

test("recusa de setter tenta todos os valores, apaga o disco e tenta de novo pela memória",function()
    local s=fixture(); s.enter(); s.tick(1); s.refused="test_cameraOverShoulder"; s.ui.Leave(true); s.tick(3)
    equal(s.store,nil); assert(s.ui.RecoveryPending()); assert(#s.records>=1)
    near(tonumber(s.vars.test_cameraHeadMovementStrength),tonumber(original.test_cameraHeadMovementStrength))
    local count=#s.records; s.tick(3); equal(#s.records,count)
    s.refused=nil; s.ui.Leave(true); s.restored()
    s.enter(); s.tick(1); assert(s.zoom<s.originalZoom); s.ui.Leave(true); s.restored()
end)

test("aplicação parcial recusada recompõe câmera e não deixa erro permanente na próxima abertura",function()
    local s=fixture(); s.refused="CameraKeepCharacterCentered"; s.enter(); s.tick(1)
    equal(s.store,nil); equal(#s.records,1)
    for name,value in pairs(original) do near(tonumber(s.vars[name]),tonumber(value)) end
    s.refused=nil; s.ui.Leave(true); s.enter(); s.tick(1); assert(s.store)
    s.ui.Leave(true); s.restored()
end)

test("falha ao guardar recuperação nunca aplica câmera e alpha secreto não é serializado",function()
    local s=fixture(); s.failSave=true; s.enter(); s.tick(1); equal(#s.calls,0); equal(s.store,nil)
    s.failSave=false; s.ui.Leave(true); s.restored()
    s=fixture(); s.secretAlpha=s.env.MainMenuBar; s.enter(); s.tick(1)
    equal(s.env.MainMenuBar.alpha,.73); assert(#s.records>0)
    s.secretAlpha=nil; s.ui.Leave(true); s.restored()
end)

test("modelo secreto aborta câmera sem persistir o valor ou afetar interface nativa",function()
    local s=fixture(); s.modelHeight=s.secret; s.enter(); s.tick(2)
    equal(#s.calls,0); equal(s.store,nil); near(s.env.MainMenuBar.alpha,.73); equal(#s.records,1)
end)

test("container carregado durante diálogo herda fade sem perder alpha original",function()
    local s=fixture(); s.enter(); s.tick(1)
    local fresh={alpha=.41}; function fresh:GetAlpha() return self.alpha end; function fresh:SetAlpha(a) self.alpha=a end
    s.env.MultiBar7=fresh; s.ui.Handle("ADDON_LOADED","Blizzard_Test"); equal(fresh.alpha,0)
    s.ui.Handle("ADDON_LOADED","Blizzard_Test"); s.ui.Leave(true); near(fresh.alpha,.41); s.restored()
end)

test("reexibição nativa de chat ou tracker permanece recolhida até sair do diálogo",function()
    local s=fixture(); s.enter(); s.tick(1)
    s.env.ChatFrame1.alpha=1; s.env.ObjectiveTrackerFrame.alpha=1
    s.tick(.2); equal(s.env.ChatFrame1.alpha,0); equal(s.env.ObjectiveTrackerFrame.alpha,0)
    s.ui.Leave(); s.tick(1); s.restored()
end)

local function popups(s)
    s.popups,s.hooks,s.hidden={},{},{}
    s.env.GetTime=function() return s.now end
    s.env.hooksecurefunc=function(name,callback)
        equal(name,"StaticPopup_Show"); equal(type(callback),"function"); s.hooks[#s.hooks+1]=callback
    end
    s.env.StaticPopup_Show=function(which)
        s.popups[which]=true
        for _,callback in ipairs(s.hooks) do callback(which) end
    end
    s.env.StaticPopup_Hide=function(which) s.popups[which]=nil; s.hidden[#s.hidden+1]=which end
    function s.env.UIParent:UnregisterEvent() error("evento experimental não pode ser desregistrado") end
    local setter=s.env.C_CVar.SetCVar
    s.env.C_CVar.SetCVar=function(name,value)
        local ok=setter(name,value)
        if ok and name:sub(1,5)=="test_" then s.env.StaticPopup_Show("EXPERIMENTAL_CVAR_WARNING") end
        return ok
    end
end

test("câmera ligada fecha só o aviso experimental causado pelo próprio NerdWow",function()
    local s=fixture(); popups(s)
    s.enter(); s.tick(1)
    equal(#s.hooks,1); equal(s.popups.EXPERIMENTAL_CVAR_WARNING,nil); assert(#s.hidden>=1)
    for _,which in ipairs(s.hidden) do equal(which,"EXPERIMENTAL_CVAR_WARNING") end
    s.env.StaticPopup_Show("DELETE_ITEM"); equal(s.popups.DELETE_ITEM,true)
    s.tick(2); s.env.StaticPopup_Show("EXPERIMENTAL_CVAR_WARNING"); equal(s.popups.EXPERIMENTAL_CVAR_WARNING,true)
    equal(#s.records,0); s.ui.Leave(true); s.restored()
    s.popups.EXPERIMENTAL_CVAR_WARNING=nil; s.tick(3)
    s.env.StaticPopup_Show("EXPERIMENTAL_CVAR_WARNING"); equal(s.popups.EXPERIMENTAL_CVAR_WARNING,true)
    s.enter(); s.tick(1); equal(#s.hooks,1); s.ui.Leave(true); s.restored()
end)

test("câmera desligada não instala gancho nem esconde aviso experimental",function()
    local s=fixture(); popups(s); s.prefs.cameraEnabled=false
    s.enter(); s.tick(1)
    equal(#s.hooks,0); equal(#s.hidden,0)
    s.env.StaticPopup_Show("EXPERIMENTAL_CVAR_WARNING"); equal(s.popups.EXPERIMENTAL_CVAR_WARNING,true)
    s.ui.Leave(true); s.tick(1); equal(#s.hidden,0)
end)

test("falha ao esconder aviso experimental vira diagnóstico sem erro de Lua",function()
    local s=fixture(); popups(s)
    s.env.StaticPopup_Hide=function() error("hide_error") end
    s.enter(); s.tick(1)
    assert(#s.records>=1); equal(s.records[1].code,"camera_warning_failed")
    s.ui.Leave(true)
end)

-- D5 (0.15.3, decisão do usuário): com a bolsa do NerdWow desligada, o comércio recolhe o HUD como as
-- conversas; só as bolsas da Blizzard ficam visíveis e clicáveis (vão no escudo de cliques).
local function nativeBag(s,name,shown,rect)
    s.env[name]={alpha=.9,shown=shown,rect=rect,SetAlpha=function(self,value) self.alpha=value end,GetAlpha=function(self) return self.alpha end,
        IsShown=function(self) return self.shown end,IsVisible=function(self) return self.shown end,
        GetRect=function(self) return self.rect[1],self.rect[2],self.rect[3],self.rect[4] end,GetEffectiveScale=function() return 1 end,
        Hide=function() error("bolsa da Blizzard escondida por Hide") end,SetPoint=function() error("bolsa da Blizzard movida") end}
    return s.env[name]
end
-- Ponto (x,y) em unidades do UIParent 1280×720 coberto por alguma parte visível do escudo.
local function shielded(s,x,y)
    local W,H=1280,720
    for _,f in ipairs(s.frames) do
        if f.mouse and f.shown then
            local L,R,T,B
            for _,p in ipairs(f.points or {}) do
                local rx=p[3]:find("LEFT") and 0 or W
                local ry=p[3]:find("TOP") and H or 0
                if p[1]=="TOPLEFT" then L,T=rx+p[4],ry+p[5] else R,B=rx+p[4],ry+p[5] end
            end
            if L and x>=L and x<=R and y<=T and y>=B then return true end
        end
    end
    return false
end
test("comércio recolhe a interface e as bolsas da Blizzard como as conversas e devolve tudo ao fechar",function()
    local s=fixture()
    -- Bolsas abertas pelo MerchantFrame_OnShow: alpha 0 e escudo de cliques, sem Hide nem CloseAllBags.
    for _,name in ipairs({"ContainerFrame1","ContainerFrame6","ContainerFrameCombinedBags"}) do
        s.env[name]={alpha=.9,shown=true,SetAlpha=function(self,value) self.alpha=value end,GetAlpha=function(self) return self.alpha end,
            IsShown=function(self) return self.shown end,Hide=function() error("bolsa da Blizzard escondida por Hide") end}
    end
    s.ui.Enter({kind="merchant",npc={creatureID=777}}); s.tick(1)
    for _,name in ipairs({"MainActionBar","ChatFrame1","PlayerFrame","ContainerFrame1","ContainerFrame6","ContainerFrameCombinedBags"}) do
        equal(s.env[name].alpha,0,name)
    end
    assert(shielded(s,900,200) and shielded(s,100,600),"escudo de cliques cobre a tela inteira no comércio")
    assert(s.store,"câmera continua conforme a opção")
    s.ui.Leave(); s.tick(1); s.restored()
    for _,name in ipairs({"ContainerFrame1","ContainerFrame6","ContainerFrameCombinedBags"}) do equal(s.env[name].alpha,.9,name) end
    -- Conversa que leva ao vendedor: a cena já aberta continua com o HUD recolhido.
    local open=fixture(); open.enter(); open.tick(1); equal(open.env.ChatFrame1.alpha,0)
    open.ui.Enter({kind="merchant",npc={creatureID=777}}); open.tick(1)
    for _,name in ipairs({"MainActionBar","ChatFrame1","PlayerFrame"}) do equal(open.env[name].alpha,0) end
    equal(#open.records,0); open.ui.Leave(); open.tick(1); open.restored()
end)

test("D5: comércio com a bolsa desligada recolhe o HUD e deixa só as bolsas da Blizzard visíveis e clicáveis",function()
    local s=fixture()
    local combined=nativeBag(s,"ContainerFrameCombinedBags",true,{840,85,430,238})
    local closed=nativeBag(s,"ContainerFrame1",false,{0,0,10,10})
    s.ui.Enter({kind="merchant",npc={creatureID=777},nativeBags=true}); s.tick(1)
    for _,name in ipairs({"MainActionBar","MainMenuBar","MicroMenu","MinimapCluster","ObjectiveTrackerFrame","ChatFrame1","PlayerFrame"}) do
        equal(s.env[name].alpha,0,name)
    end
    equal(combined.alpha,.9); equal(closed.alpha,.9)
    -- Escudo: cobre o resto da tela, com um vão exato sobre as bolsas.
    assert(shielded(s,100,100) and shielded(s,1275,600) and shielded(s,900,400) and shielded(s,900,40),"escudo fora das bolsas")
    assert(not shielded(s,900,200) and not shielded(s,1265,90),"bolsa da Blizzard coberta pelo escudo")
    -- Outra bolsa abre e a Blizzard reposiciona: o vão acompanha no batimento seguinte.
    combined.rect={700,85,430,238}; s.tick(.2)
    assert(not shielded(s,750,200) and shielded(s,650,200),"vão acompanha as bolsas")
    -- Ao fechar o vendedor tudo volta: HUD, bolsas no alfa de antes e escudo escondido.
    s.ui.Leave(); s.tick(1); s.restored()
    equal(combined.alpha,.9); equal(closed.alpha,.9)
    for _,f in ipairs(s.frames) do if f.mouse then equal(f.shown,false) end end
end)

-- 0.19.0: o PortraitButton (ícone da bolsa) sai da borda do frame; o vão inclui os controles que saem dela.
test("vão do escudo inclui o PortraitButton que sai da borda da bolsa",function()
    local s=fixture()
    local combined=nativeBag(s,"ContainerFrameCombinedBags",true,{840,85,430,238})
    local portrait={IsVisible=function() return true end,IsMouseClickEnabled=function() return true end,
        GetRect=function() return 820,300,44,44 end,GetEffectiveScale=function() return 1 end}
    local hidden={IsVisible=function() return false end,IsMouseClickEnabled=function() return true end,
        GetRect=function() return 0,0,40,40 end,GetEffectiveScale=function() return 1 end}
    local inner={IsVisible=function() return true end,IsMouseClickEnabled=function() return true end,
        GetRect=function() return 900,100,37,37 end,GetEffectiveScale=function() return 1 end}
    combined.GetChildren=function() return portrait,hidden,inner end
    s.ui.Enter({kind="merchant",npc={creatureID=777},nativeBags=true}); s.tick(1)
    assert(not shielded(s,830,335),"PortraitButton coberto pelo escudo")
    assert(shielded(s,20,20) and shielded(s,810,335),"escudo fora da bolsa e do ícone")
    local controls=s.n.NativeBags.Controls(); equal(#controls,1); equal(controls[1].frame,portrait)
    equal(#s.n.NativeBags.ClickRects(),2)
    s.ui.Leave(); s.tick(1); s.restored()
end)

-- 0.16.2: o vão é a união exata, não o retângulo envolvente; o HUD escondido entre as bolsas fica coberto.
test("vão do escudo segue a união exata de bolsas separadas e desalinhadas",function()
    local s=fixture()
    nativeBag(s,"ContainerFrame1",true,{1000,85,270,200})
    local two=nativeBag(s,"ContainerFrame2",true,{700,300,250,150})
    s.ui.Enter({kind="merchant",npc={creatureID=777},nativeBags=true}); s.tick(1)
    assert(not shielded(s,1100,200) and not shielded(s,800,400),"bolsas livres para o clique")
    assert(shielded(s,975,200) and shielded(s,975,400) and shielded(s,1100,400) and shielded(s,800,200),"vazios entre as bolsas cobertos")
    assert(shielded(s,100,100) and shielded(s,1275,600),"resto da tela coberto")
    -- Uma bolsa fecha: o vão dela some no batimento seguinte.
    two.shown=false; s.tick(.2)
    assert(shielded(s,800,400) and not shielded(s,1100,200),"bolsa fechada volta a ser coberta")
    s.ui.Leave(); s.tick(1); s.restored()
end)

test("D5: exceção das bolsas só vale no vendedor com a bolsa desligada, inclusive vindo de conversa",function()
    -- Conversa (mesmo com nativeBags por engano) recolhe as bolsas.
    local talk=fixture(); local bag=nativeBag(talk,"ContainerFrameCombinedBags",true,{840,85,430,238})
    talk.ui.Enter({npc={creatureID=777},nativeBags=true}); talk.tick(1)
    equal(bag.alpha,0); assert(talk.env.MainActionBar.alpha==0)
    -- A conversa leva ao vendedor com a bolsa desligada: a cena continua e só as bolsas reaparecem.
    talk.ui.Enter({kind="merchant",npc={creatureID=777},nativeBags=true}); talk.tick(.2)
    equal(bag.alpha,.9); equal(talk.env.MainActionBar.alpha,0); equal(talk.env.ChatFrame1.alpha,0)
    assert(not shielded(talk,900,200),"bolsa clicável depois da troca")
    talk.ui.Leave(); talk.tick(1); talk.restored(); equal(bag.alpha,.9); equal(#talk.records,0)
    -- Vendedor com a bolsa ligada: bolsas recolhidas, como antes.
    local on=fixture(); local other=nativeBag(on,"ContainerFrameCombinedBags",true,{840,85,430,238})
    on.ui.Enter({kind="merchant",npc={creatureID=777}}); on.tick(1)
    equal(other.alpha,0); assert(shielded(on,900,200),"bolsa ligada: escudo cobre a tela inteira")
    on.ui.Leave(); on.tick(1); on.restored(); equal(other.alpha,.9)
end)

test("D5: combate com o vendedor aberto e a bolsa desligada devolve HUD e escudo como nas conversas",function()
    local s=fixture(); local bag=nativeBag(s,"ContainerFrameCombinedBags",true,{840,85,430,238})
    s.ui.Enter({kind="merchant",npc={creatureID=777},nativeBags=true}); s.tick(1)
    equal(s.env.PlayerFrame.alpha,0)
    s.ui.Handle("PLAYER_REGEN_DISABLED"); s.combat=true; s.tick(.3)
    near(s.env.PlayerFrame.alpha,.73); near(s.env.MainActionBar.alpha,.73); equal(bag.alpha,.9)
    for _,f in ipairs(s.frames) do if f.mouse then equal(f.shown,false) end end
    s.combat=false; s.ui.Leave(true); s.restored(); equal(bag.alpha,.9)
end)

test("trocas de momentos com fonte pendente conservam câmera HUD e recuperação",function()
    local f=flow(); f.controller.Refresh(); f.effects.tick(.3); local saved=t.serialize(f.effects.store)
    local zoom=f.effects.zoom
    for _,moment in ipairs({"PROGRESS","COMPLETE","OFFER"}) do
        f.source=t.parchment.source(moment); f.source.npc.creatureID=777; f.wait=true
        f.controller.Refresh(); equal(f.visible,true); equal(t.serialize(f.effects.store),saved); equal(f.effects.zoom,zoom)
        f.wait=false; f.callbacks.Ready(); f.flush(); equal(t.serialize(f.effects.store),saved)
    end
    f.controller.Close(); f.effects.tick(1); f.effects.restored()
end)

test("diálogo aberto continua utilizável em combate com câmera e HUD restaurados",function()
    for _,moment in ipairs({"OFFER","PROGRESS","COMPLETE"}) do
        local f=flow(moment); f.controller.Refresh(); f.effects.tick(1)
        f.effects.ui.Handle("PLAYER_REGEN_DISABLED"); f.controller.Handle("PLAYER_REGEN_DISABLED")
        f.effects.combat=true; f.native.combat=true
        f.effects.restored(); equal(f.visible,true)
        assert(f.native.api.KeyAllowed(true)); f.controller.Key("SPACE"); equal(f.typing,false)
        if moment=="COMPLETE" then f.controller.Key("2") end
        f.controller.Key("SPACE"); equal(f.action,moment=="OFFER" and "ACCEPT" or moment=="PROGRESS" and "CONTINUE" or "FINISH")
        equal(f.reports,nil); f.controller.Close(); equal(f.visible,false); f.effects.restored()
    end
end)

test("falha da view desligamento e saída restauram efeitos sem deixar missão sem tela",function()
    for _,kind in ipairs({"failure","toggle","world"}) do
        local f=flow(); f.controller.Refresh(); f.effects.tick(1)
        if kind=="failure" then f.controller.Fail("render_error")
        elseif kind=="toggle" then f.enabled=false; f.controller.Toggle()
        else f.effects.ui.Handle("PLAYER_LEAVING_WORLD"); f.controller.Handle("PLAYER_LEAVING_WORLD") end
        f.effects.tick(1); f.effects.restored(); equal(f.visible,false); equal(f.native.root.alpha,.75)
    end
end)

test("conversa nova em combate permanece nativa e frames protegidos continuam recusados",function()
    local f=flow(); f.native.combat=true; f.effects.combat=true; f.controller.Refresh()
    equal(f.visible,false); equal(#f.effects.calls,0); equal(f.native.root.alpha,.75)
    f=flow(); f.controller.Refresh(); f.effects.tick(1)
    f.controller.Handle("PLAYER_REGEN_DISABLED"); f.native.combat=true; f.effects.combat=true
    f.native.env.QuestFrame.protected=true; f.controller.Refresh()
    f.effects.restored(); equal(f.visible,false); assert(f.reports)
end)

test("novos eventos de efeitos na composição não acrescentam capturas ao diário",function()
    local c=t.client(); c.start(); local before=t.serialize(c.saved())
    for _,event in ipairs({"PLAYER_LOGOUT","UNIT_ENTERED_VEHICLE","PLAYER_CONTROL_LOST","CINEMATIC_START","PLAY_MOVIE"}) do c.fire(event,"player") end
    equal(t.serialize(c.saved()),before)
end)

test("primeira pessoa preserva câmera e valores secretos de CVar não entram na recuperação",function()
    local s=fixture(); s.zoom=0; s.originalZoom=0; s.enter(); s.tick(1)
    equal(#s.calls,0); s.ui.Leave(true); s.restored()
    s=fixture(); s.vars.test_cameraOverShoulder=s.secret; s.enter(); s.tick(1)
    equal(#s.calls,0); equal(s.store,nil); equal(#s.records,1)
end)

test("erro de alpha restaura os demais controles e uma nova saída repete o valor pendente",function()
    local s=fixture(); s.enter(); s.tick(1); s.failAlpha=s.env.MainMenuBar
    s.ui.Leave(true); equal(s.env.MinimapCluster.alpha,.73); equal(s.store,nil)
    equal(s.env.MainMenuBar.alpha,0); equal(#s.records,1)
    s.failAlpha=nil; s.ui.Leave(true); s.restored()
end)

test("falha ao criar animação restaura imediatamente em vez de deixar a câmera aplicada",function()
    local s=fixture(); local create=s.env.CreateFrame
    s.env.CreateFrame=function(kind,...)
        -- Modelo e as quatro partes do escudo já existem: a falha cai no quadro de animação.
        if kind=="Frame" and #s.frames>=5 then error("update_frame_failed") end
        return create(kind,...)
    end
    s.enter(); s.restored(); equal(#s.records,1)
end)

local function bootClient(record)
    local saved={schemaVersion=1,cinematicSession=6,cinematicRecovery=record}
    local c=t.client(nil,saved); local vars={}; for key in pairs(original) do vars[key]="0" end
    local camera={zoom=3,calls=0}
    c.env.C_CVar={GetCVar=function(name) return vars[name] end,GetCVarInfo=function() end,
        SetCVar=function(name,value) assert(original[name]); camera.calls=camera.calls+1; vars[name]=value; return true end}
    c.env.GetCameraZoom=function() return camera.zoom end
    c.env.CameraZoomIn=function(diff) camera.calls=camera.calls+1; camera.zoom=camera.zoom-diff end
    c.env.CameraZoomOut=function(diff) camera.calls=camera.calls+1; camera.zoom=camera.zoom+diff end
    return c,vars,camera
end

test("Bootstrap recupera na entrada no mundo o registro da sessão anterior uma única vez",function()
    local c,vars,camera=bootClient({version=2,session=6,characterKey=t.A,zoom=18.75,cvars=clone(original)})
    c.start(); equal(c.settings().cinematicRecovery,nil); equal(c.settings().cinematicSession,7); near(camera.zoom,18.75)
    equal(t.serialize(vars),t.serialize(original)); equal(#c.saved().events,2)
    local calls=camera.calls; camera.zoom=9
    c.fire("PLAYER_ENTERING_WORLD",false,false); c.fire("PLAYER_REGEN_ENABLED")
    equal(camera.calls,calls); equal(camera.zoom,9)
end)

test("Bootstrap migra o registro da versão 1 sem aplicar zoom nem CVars",function()
    local c,vars,camera=bootClient({version=1,characterKey=t.A,zoom=3.999998807907105,cvars=clone(original)})
    c.start(); equal(c.settings().cinematicRecovery,nil); equal(camera.calls,0); equal(camera.zoom,3)
    for _,value in pairs(vars) do equal(value,"0") end
end)

test("área de recuperação descarta false inválido com diagnóstico",function()
    local c=t.client(nil,{schemaVersion=1,cinematicRecovery=false}); c.start()
    equal(c.namespace.database.ReadCinematicRecovery(),nil); equal(c.settings().cinematicRecovery,nil)
    local count=0; for _,entry in ipairs(c.diagnostics().entries) do if entry.code=="camera_recovery_invalid" then count=count+1 end end
    equal(count,1)
end)

test("Bootstrap liga efeitos ao diálogo e combate sem gravar eventos ou acionar câmera com cinema desligado",function()
    local c=t.client(); local surface=t.surfaces.wire(c); local log={}
    c.namespace.ConversationPlatform.CanPresent=function(retained) return not c.inCombat or retained==true end
    local create=c.namespace.CinematicIntegration.New
    c.namespace.CinematicIntegration.New=function(options)
        local actual=create(options); local proxy={}
        for _,key in ipairs({"Enter","Leave","Suspend","Recover","Handle"}) do
            local method=key
            proxy[method]=function(...)
                log[#log+1]=method
                return actual[method](...)
            end
        end
        return proxy
    end
    c.start(); c.fire("GOSSIP_SHOW"); c.flush(); equal(surface.visible,true)
    local enters=0; for _,key in ipairs(log) do if key=="Enter" then enters=enters+1 end end
    assert(enters>0); c.fire("PLAYER_REGEN_DISABLED"); c.inCombat=true; equal(surface.visible,true)
    local before=t.serialize(c.saved()); c.command("dialogo"); equal(surface.visible,false)
    equal(t.serialize(c.saved()),before)
    enters=0; for _,key in ipairs(log) do if key=="Enter" then enters=enters+1 end end
    c.fire("GOSSIP_SHOW"); c.flush()
    local after=0; for _,key in ipairs(log) do if key=="Enter" then after=after+1 end end; equal(after,enters)
    local leave=false; for _,key in ipairs(log) do if key=="Leave" then leave=true end end; assert(leave)
end)

test("capítulo ativo usa widgets reais e alterações só afetam próxima abertura dos efeitos",function()
    local book=t.configuration.scene(); book.open(); book.select("Câmera e interface")
    local camera=book.control("camera","Button"); local zoom=book.control("zoom","Slider"); local hud=book.control("interface","Button")
    equal(camera.enabled,true); equal(hud.enabled,true); equal(zoom.minimum,1); equal(zoom.maximum,5)
    zoom:SetValue(5); equal(book.root.cameraIntensity,5); camera.scripts.OnClick(camera); equal(book.root.cameraEnabled,false)
    hud.scripts.OnClick(hud); equal(book.root.hideGameUI,false)
    book.select("Restaurar padrões")
    equal(book.root.cameraEnabled,true); equal(book.root.hideGameUI,true); equal(book.root.cameraIntensity,3)
    book.n.ConfigurationUI.Close()
end)

return {fixture=fixture,flow=flow}
