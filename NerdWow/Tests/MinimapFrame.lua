-- Minimapa redesenhado (Dev/Minimapa.md): regras puras (Interface/MinimapFrame.lua) e a integração
-- (Integration/MinimapFrame.lua) no cliente simulado dos cantos, com os quadros nativos da Blizzard simulados como na
-- 12.1.7 (Minimap dentro do MinimapCluster, faixa, indicadores, calendário, relógio e compartimento de addons).
local t=...
local test,equal=t.test,t.equal
local function near(a,b,eps) return math.abs(a-b)<=(eps or 1e-6) end

test("medidas do minimapa seguem o mockup e o tamanho do disco e do texto",function()
    local M=t.core().MinimapFrame
    local L=M.Layout(10,100,nil,1)
    assert(near(L.d,74)); assert(near(L.head.width,86)); assert(near(L.disc.orbit,37+1.7)); assert(near(L.disc.rim,74+6.8))
    assert(near(L.head.height,10.8+2)); assert(near(L.disc.top,L.head.height+4.2)); assert(near(L.clock.top,L.disc.top+74+4.2))
    assert(near(L.height,L.clock.top+L.clock.height)); assert(L.width>=L.head.width)
    -- Tamanho do disco (70–150%) só muda o disco; o texto maior engrossa a faixa e o relógio.
    local big=M.Layout(10,150,nil,1); assert(near(big.d,111)); assert(near(big.head.height,L.head.height))
    equal(M.Layout(10,999).size,1.5); equal(M.Layout(10,-5).size,.7)
    local text=M.Layout(10,100,nil,2); assert(text.head.height>L.head.height); assert(text.clock.height>L.clock.height); assert(near(text.d,74))
    -- Sem faixa nem relógio: sobra o disco com o aro.
    local bare=M.Layout(10,100,{zone=false,tracking=false,calendar=false,clock=false})
    equal(bare.head.shown,false); equal(bare.clock.shown,false); assert(bare.height<L.height)
    -- Lugar padrão do .mmap: .9u do alto e 1,4u da direita.
    local b=M.Bounds(1920,1080,19.2,100)
    assert(near(b.top,.9*19.2)); assert(near(b.left+b.width,1920-1.4*19.2))
end)

test("cor do território nome e coordenadas seguem as regras da Blizzard",function()
    local M=t.core().MinimapFrame
    local function same(a,b) return near(a[1],b[1]) and near(a[2],b[2]) and near(a[3],b[3]) end
    assert(same(M.ZoneColor("sanctuary"),{.41,.8,.94})); assert(same(M.ZoneColor("friendly"),{.1,1,.1}))
    assert(same(M.ZoneColor("hostile"),{1,.1,.1})); assert(same(M.ZoneColor("contested"),{1,.7,0})); assert(same(M.ZoneColor("arena"),{1,.1,.1}))
    -- "combat" não tem cor própria no texto (Minimap_Update): fica na cor normal, como no jogo; a dica usa COMBAT_ZONE.
    assert(same(M.ZoneColor("combat"),M.NORMAL)); assert(same(M.ZoneColor(nil),M.NORMAL)); equal(M.TERRITORY_TIP.combat[1],"COMBAT_ZONE")
    local formats={tenths="%.1f, %.1f",integer="%d, %d"}
    equal(M.Coords(.5281,.4302,true,formats),"52.8, 43.0"); equal(M.Coords(.5281,.4302,false,formats),"53, 43")
    -- Instância, mapa sem posição, valor secreto (nil) ou fora de 0..1: traço, sem erro.
    equal(M.Coords(nil,nil,true,formats),"—"); equal(M.Coords(0/0,.5,true,formats),"—"); equal(M.Coords(1.2,.5,true,formats),"—")
    equal(M.Coords(.5,.5,true,{tenths="%q %q %q"}),"—")
end)

test("zoom níveis do jogo rótulo relógio e ângulos",function()
    local M=t.core().MinimapFrame
    equal(M.Zoom(0,6,1),1); equal(M.Zoom(5,6,1),5); equal(M.Zoom(0,6,-1),0); equal(M.Zoom(9,6,0),5)
    equal(M.EnterZoom("keep",6),nil); equal(M.EnterZoom("3",6),3); equal(M.EnterZoom("9",6),5); equal(M.EnterZoom("x",6),nil)
    local label=M.Label("Dornogal",1,6,{"Bruxa Velha","Bruxa Velha","Baú"})
    assert(label:find("Minimapa de Dornogal, zoom 2 de 6.",1,true),label); assert(label:find("Perto: Bruxa Velha, Baú.",1,true),label)
    assert(M.Label(nil,0,6,{}):find("Nada rastreado por perto",1,true))
    -- 0.26.2: as ondas próprias saíram (o sinal é o nativo do Minimap).
    equal(M.Ping,nil); equal(M.PingWave,nil); equal(M.PingFraction,nil)
    equal(M.ClockText(21,9,"24"),"21:09"); equal(M.ClockText(21,9,"12"),"9:09"); equal(M.ClockText(0,5,"12"),"12:05"); equal(M.ClockText(nil,1,"24"),nil)
    local x,y=M.Orbit(90,10); assert(near(x,10) and near(y,0)); x,y=M.Orbit(0,10); assert(near(x,0) and near(y,10))
    equal(M.FromMath(225),225); equal(M.FromMath(0),90)
    -- Botão do NerdWow no aro: a distância da borda pode vir do minimapa novo, sem mudar o padrão de 8.
    local B=t.core().MinimapButton
    local bx=B.Position(0,198,198,"ROUND"); assert(near(bx,107))
    bx=B.Position(0,198,198,"ROUND",3); assert(near(bx,102)); assert(near(B.Angle(0,50,198,198,3),90))
end)

-- Cena: cliente dos cantos + quadros nativos do minimapa (12.1.7) simulados.
local function scene(width,height,options)
    options=options or {}
    width,height=width or 1920,height or 1080
    -- options.chat (0.27.0): com o chat da Blizzard (cena da janela Itens da conta).
    local s=t.configuration.cornersScene(width,height,{chat=options.chat==true})
    local env,parent=s.r.env,s.r.parent
    s.menus={}; s.lines={}; s.cvars={}; s.zoomLevel=1; s.pvp="sanctuary"; s.forbidden={}; s.ping={0,0}
    local create=env.CreateFrame
    local function frame(kind,name,owner,template)
        local f=create(kind,name,owner,template)
        -- Como no jogo: ao trocar de pai, estrato e nível são refeitos a partir do pai novo, salvo se travados.
        f.SetParent=function(self,p)
            self.parent=p
            if not self.fixedStrata and p then self.strata=p.strata or self.strata end
            if not self.fixedLevel and p then self.level=p:GetFrameLevel()+1 end
        end
        f.SetFixedFrameStrata=function(self,value) self.fixedStrata=value end
        f.SetFixedFrameLevel=function(self,value) self.fixedLevel=value end
        f.HasFixedFrameStrata=function(self) return self.fixedStrata==true end
        f.HasFixedFrameLevel=function(self) return self.fixedLevel==true end
        f.GetEffectiveScale=function(self) local k,p=self.scale or 1,self.parent; while p do k=k*(p.scale or 1); p=p.parent end; return k end
        f.GetEffectiveAlpha=function(self) return self.alpha or 1 end
        f.GetPoint=function(self,index) local p=(self.points or {})[index or 1]; if p then return unpack(p) end end
        f.GetScale=function(self) return self.scale or 1 end
        f.GetFrameStrata=function(self) return self.strata or "MEDIUM" end
        f.GetName=function(self) return self.name end
        f.IsMouseEnabled=function(self) return self.mouse==true end
        f.IsMouseWheelEnabled=function(self) return self.wheel==true end
        f.EnableMouseWheel=function(self,enabled) self.wheel=enabled end
        -- 12.1.7: MINIMAP_PING é CallbackEvent (não entra por RegisterEvent) com HasRestrictions (o RegisterEventCallback
        -- dele por addon é ADDON_ACTION_FORBIDDEN).
        local register=f.RegisterEvent
        f.RegisterEvent=function(self,event)
            if event=="MINIMAP_PING" then error("MINIMAP_PING não é registrável por RegisterEvent") end
            return register(self,event)
        end
        f.RegisterEventCallback=function(_,event) s.forbidden[#s.forbidden+1]="RegisterEventCallback "..tostring(event) end
        return f
    end
    env.CreateFrame=function(kind,name,owner,template) return frame(kind,name,owner,template) end
    local cluster=frame("Frame","MinimapCluster",parent); cluster:SetSize(256,256); cluster:SetPoint("TOPRIGHT",parent,"TOPRIGHT",0,0); cluster:Show()
    cluster:EnableMouse(true); cluster:EnableMouseWheel(true)
    cluster.ZoneTextButton=frame("Button",nil,cluster); cluster.ZoneTextButton:EnableMouse(true); cluster.ZoneTextButton:Show()
    cluster.Tracking=frame("Frame",nil,cluster); cluster.Tracking:Show()
    cluster.Tracking.Button=frame("Button",nil,cluster.Tracking); cluster.Tracking.Button:EnableMouse(true)
    cluster.Tracking.Button.menuGenerator=function() end
    cluster.IndicatorFrame=frame("Frame",nil,cluster); cluster.IndicatorFrame.MailFrame=frame("Frame",nil,cluster.IndicatorFrame)
    cluster.IndicatorFrame.MailFrame:EnableMouse(true)
    cluster.MinimapContainer=frame("Frame",nil,cluster); cluster.MinimapContainer:SetSize(215,226); cluster.MinimapContainer:Show()
    cluster.MinimapContainer.PlayerCoords=frame("Frame",nil,cluster.MinimapContainer)
    local map=frame("Frame","Minimap",cluster.MinimapContainer); map:SetSize(198,198); map:SetPoint("CENTER",cluster.MinimapContainer,"CENTER",0,0); map:Show()
    map:EnableMouse(true); map:SetFrameStrata("LOW"); map:SetFrameLevel(3)
    s.nativeLayers={strata="LOW",level=3}
    function map:GetZoom() return s.zoomLevel end
    function map:GetZoomLevels() return 6 end
    -- Camada do terreno: o jogo só a refaz na troca de zoom, na escala efetiva daquele momento.
    function map:SetZoom(level) assert(level>=0 and level<=5); s.zoomLevel=level; s.renderedAt=self:GetEffectiveScale() end
    s.pingReads=0
    function map:GetPingPosition() s.pingReads=s.pingReads+1; return s.ping[1],s.ping[2] end
    s.renderedAt=map:GetEffectiveScale()
    -- Terreno desenhado no disco: estrato e nível nativos e a camada feita na escala efetiva atual.
    function s.terrainDrawn()
        return map.strata==s.nativeLayers.strata and map.level==s.nativeLayers.level and s.renderedAt~=nil
            and math.abs(s.renderedAt-map:GetEffectiveScale())<1e-9
    end
    env.C_Minimap={GetDrawGroundTextures=function() return true end}
    map.ZoomIn=frame("Button",nil,map); map.ZoomIn:EnableMouse(true); map.ZoomOut=frame("Button",nil,map); map.ZoomOut:EnableMouse(true)
    map.ZoomHitArea=frame("Frame",nil,map); map.ZoomHitArea:EnableMouse(true); map.ZoomHitArea:EnableMouseWheel(true)
    cluster.MinimapContainer.Minimap=map
    env.MinimapCluster,env.Minimap=cluster,map
    env.MinimapCompassTexture=map:CreateTexture(nil,"OVERLAY")
    env.GameTimeFrame=frame("Button","GameTimeFrame",cluster); env.GameTimeFrame:EnableMouse(true)
    env.TimeManagerClockButton=frame("Button","TimeManagerClockButton",cluster); env.TimeManagerClockButton:EnableMouse(true)
    env.AddonCompartmentFrame=frame("Button","AddonCompartmentFrame",cluster); env.AddonCompartmentFrame:EnableMouse(true)
    env.AddonCompartmentFrame.registeredAddons={{text="Outro addon"},{text="Mais um"}}
    env.AddonCompartmentFrame.menuGenerator=function() end
    env.MenuUtil={CreateContextMenu=function(owner,generator) s.menus[#s.menus+1]={owner=owner,generator=generator} end}
    env.C_PvP={GetZonePVPInfo=function() return s.pvp,false,s.faction end}
    env.GetMinimapZoneText=function() return s.zone or "Dornogal" end
    env.GetZoneText=function() return "Dornogal" end
    env.GetSubZoneText=function() return s.sub or "" end
    local secret={}
    env.issecretvalue=function(v) return v==secret end
    env.C_Map.GetPlayerMapPosition=function(id) if s.instance then return nil end; return {x=.5281,y=s.secretY and secret or .4302,GetXY=function() error("não chamar o mixin de vetor") end} end
    env.HasNewMail=function() return s.mail==true end
    env.GetLatestThreeSenders=function() return "Casa de Leilões","Thalyra" end
    env.C_Calendar={GetNumPendingInvites=function() return s.invites or 0 end}
    env.C_DateAndTime={GetCurrentCalendarTime=function() return {monthDay=13,month=12,year=2026} end}
    env.GameTime_GetTime=function() return s.time or "21:09" end
    env.GetCVarBool=function(name) return s.cvars[name] end
    env.UnitName=function(unit) return unit=="party1" and "Thalyra" or nil end
    env.SOUNDKIT={IG_MINIMAP_ZOOM_IN=1,IG_MINIMAP_ZOOM_OUT=2}; env.PlaySound=function() end
    env.GameTooltip={IsOwned=function(_,owner) return s.tipOwner==owner end,Hide=function() s.tipOwner=nil end,
        SetOwner=function(_,owner) s.tipOwner=owner; s.lines={} end,SetText=function(_,text) s.lines={text} end,
        AddLine=function(_,text) s.lines[#s.lines+1]=text end,Show=function() end}
    env.select=select; env.unpack=unpack
    s.skins={}
    local button={Skin=function(value) s.skins[#s.skins+1]=value or false end}
    t.loadModule("Integration/MinimapFrame.lua",s.n,env)
    local ui=s.n.MinimapFrameUI
    ui.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end,Button=button})
    s.mm=ui
    for _,f in ipairs(s.r.frames) do if f.scripts.OnEvent and f.events and f.events.MINIMAP_UPDATE_ZOOM then s.events=f end end
    function s.fire(event,...) s.events.scripts.OnEvent(s.events,event,...) end
    if options.enter~=false then s.fire("PLAYER_ENTERING_WORLD") end
    -- Vizinhos (geometria): MinimapCluster no padrão do Modo de edição (256×256 no alto à direita), faixa de bônus logo
    -- abaixo dele (UIWidgetBelowMinimapContainerFrame, TOPRIGHT no BOTTOMRIGHT do cluster), rastreador de objetivos
    -- abaixo da faixa e a pilha de notificações real, ancorada pelo retângulo do minimapa do NerdWow.
    if options.neighbors then
        local pw,ph=parent:GetWidth(),parent:GetHeight()
        local function rectFrame(l,b,r,tp)
            return {GetLeft=function() return l end,GetRight=function() return r end,GetBottom=function() return b end,GetTop=function() return tp end,
                GetEffectiveScale=function() return parent:GetEffectiveScale() end,IsShown=function() return true end,IsVisible=function() return true end}
        end
        s.cluster={left=pw-256,right=pw,top=ph,bottom=ph-256}
        s.bonus={left=pw-240,right=pw,top=ph-256,bottom=ph-296}
        s.tracker={left=pw-260,right=pw-10,top=ph-300,bottom=ph-620}
        env.ObjectiveTrackerFrame=rectFrame(s.tracker.left,s.tracker.bottom,s.tracker.right,s.tracker.top)
        env.UIWidgetBelowMinimapContainerFrame=rectFrame(s.bonus.left,s.bonus.bottom,s.bonus.right,s.bonus.top)
        s.sent={}
        env.C_ChatInfo={SendChatMessage=function() end,InChatMessagingLockdown=function() return false end}
        env.ChatFrameUtil={SendTell=function() end}
        env.AlertFrame={UnregisterEvent=function() end,RegisterEvent=function() end}
        env.StaticPopup_FindVisible=function() return nil end
        t.loadModule("Integration/Notifications.lua",s.n,env)
        s.nui=s.n.NotificationsUI
        s.nui.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
        s.nui.SetNowForTest(1000); s.nui.Handle("PLAYER_ENTERING_WORLD")
        ui.Apply()
    end
    return s
end
t.configuration.minimapScene=scene

test("minimapa: sem OnUpdate, posição só em movimento e relógio independente",function()
    local s=scene()
    equal(s.events.scripts.OnUpdate,nil)
    local rotation={}
    function rotation:CreateAnimation(kind) equal(kind,"Rotation"); return self end
    function rotation:SetDuration(value) self.duration=value end
    function rotation:SetDegrees(value) self.degrees=value end
    function rotation:SetLooping(value) self.loop=value end
    function rotation:IsPlaying() return self.playing end
    function rotation:Play() self.playing=true end
    function rotation:Stop() self.playing=false end
    s.mm.Surface().sweep.CreateAnimationGroup=function() return rotation end
    s.settings.Set("themeAuto",false); s.settings.Set("theme","nerdistorias")
    s.settings.Set("reduceMotion",false); s.mm.Apply()
    assert(rotation.playing); equal(rotation.duration,9); equal(rotation.degrees,-360); equal(rotation.loop,"REPEAT")
    s.settings.Set("reduceMotion",true); s.mm.Apply(); equal(rotation.playing,false)
    local reads=0
    local map=s.r.env.C_Map
    local read=map.GetPlayerMapPosition
    map.GetPlayerMapPosition=function(...) reads=reads+1; return read(...) end
    s.time="22:14"; s.tick()
    equal(reads,0); equal(s.mm.Surface().clock.label.text,"22:14")
    s.fire("PLAYER_STARTED_MOVING"); s.fire("PLAYER_STARTED_MOVING")
    local before=reads
    s.tick(); equal(reads,before+1)
    local timer=s.tickers[#s.tickers]
    equal(timer.seconds,.2)
    s.fire("PLAYER_STOPPED_MOVING"); assert(timer.cancelled)
    before=reads; s.tick(); equal(reads,before)
    s.fire("PLAYER_STARTED_MOVING")
    s.settings.Set("minimapEnabled",false); s.mm.Apply()
    for _,item in ipairs(s.tickers) do assert(item.cancelled) end
end)

test("minimapa adota o Minimap da Blizzard no disco e esconde só os nativos trocados",function()
    local s=scene()
    local surface=s.mm.Surface()
    local map=s.r.env.Minimap
    assert(surface.root:IsShown(),t.serialize(s.records)); assert(surface.adopted,t.serialize(s.records))
    equal(map.parent,surface.holder); equal(surface.holder.parent,surface.disc); local p=map.points[1]; equal(p[1],"CENTER"); equal(p[2],surface.holder)
    -- Como no Modo de edição da Blizzard: a escala vai no suporte; o Minimap fica em escala 1 e no tamanho nativo.
    assert(near(surface.holder.scale,surface.layout.d/198,1e-9),"escala do suporte fora do disco"); equal(map:GetScale(),1)
    -- O MinimapCluster (Modo de edição da Blizzard) nunca muda: nem posição, nem alfa, nem pai.
    local cluster=s.r.env.MinimapCluster
    assert(cluster.alpha==nil or cluster.alpha==1); equal(#cluster.points,1); equal(cluster.parent,s.r.parent)
    -- O suporte conserva seus encaixes; os elementos trocados estão escondidos e inertes.
    equal(cluster:IsMouseEnabled(),false); equal(cluster:IsMouseWheelEnabled(),false)
    for _,f in ipairs({cluster.ZoneTextButton,cluster.Tracking.Button,cluster.IndicatorFrame.MailFrame,s.r.env.GameTimeFrame,
        s.r.env.TimeManagerClockButton,s.r.env.AddonCompartmentFrame,map.ZoomIn,map.ZoomOut}) do
        equal(f:IsShown(),false); equal(f.mouse,false)
    end
    equal(s.r.env.MinimapCompassTexture:IsShown(),false)
    equal(map.ZoomHitArea:IsShown(),false); equal(map.ZoomHitArea:IsMouseWheelEnabled(),false)
    equal(cluster.ZoneTextButton.shown,false)
    -- Nome da zona na cor do santuário; botões seguros clicam nos nativos (ToggleWorldMap, calendário, TimeManager).
    equal(surface.zone.label.text,"Dornogal")
    local initialAlpha=surface.holder:GetAlpha()
    local initialClock=surface.clock.label:GetText()
    s.mm.SetShotFixture(true)
    equal(surface.holder:GetAlpha(),0); equal(surface.disc.fixture:IsShown(),true)
    equal(surface.zone.label:GetText(),"Distrito dos An…")
    assert(surface.zone.label:GetUnboundedStringWidth()<=surface.zone.label:GetWidth())
    equal(surface.clock.label:GetText(),"12:34")
    s.mm.SetShotFixture(false)
    equal(surface.holder:GetAlpha(),initialAlpha); equal(surface.disc.fixture:IsShown(),false)
    equal(surface.zone.label:GetText(),"Dornogal"); equal(surface.clock.label:GetText(),initialClock)
    local c=surface.zone.label.textColor; assert(near(c[1],.41,.01) and near(c[2],.8,.01) and near(c[3],.94,.01))
    equal(surface.zone:GetAttribute("type1"),"click"); equal(surface.zone:GetAttribute("clickbutton"),cluster.ZoneTextButton)
    equal(surface.calendar:GetAttribute("clickbutton"),s.r.env.GameTimeFrame)
    equal(surface.clock:GetAttribute("clickbutton"),s.r.env.TimeManagerClockButton)
    equal(surface.zone.template,"SecureActionButtonTemplate")
    -- Botão do NerdWow no aro: tamanho do mockup e distância da borda em unidades do Minimap.
    local skin=s.skins[#s.skins]; assert(skin and skin.size>0 and skin.edge>0)
    -- Notificações: o retângulo da peça inteira (faixa, disco e relógio).
    local rect=s.mm.Rect(); assert(rect.height>surface.layout.d,"retângulo sem a faixa e o relógio")
end)

test("rastreamento e compartimento abrem o menu da Blizzard e o zoom usa os níveis do jogo",function()
    local s=scene()
    local surface=s.mm.Surface()
    surface.tracking.scripts.OnClick(surface.tracking)
    equal(#s.menus,1); equal(s.menus[1].generator,s.r.env.MinimapCluster.Tracking.Button.menuGenerator); equal(s.menus[1].owner,surface.tracking)
    equal(surface.compartment:IsShown(),true); equal(surface.compartment.count.text,"2")
    surface.compartment.scripts.OnClick(surface.compartment)
    equal(s.menus[2].generator,s.r.env.AddonCompartmentFrame.menuGenerator)
    -- Zoom: + e − pelos níveis do jogo, parando nos limites; botão apagado no limite.
    surface.zoomIn.scripts.OnClick(surface.zoomIn); equal(s.zoomLevel,2)
    for _=1,9 do surface.zoomIn.scripts.OnClick(surface.zoomIn) end; equal(s.zoomLevel,5)
    s.mm.Refresh(); equal(surface.zoomIn.alpha,.45)
    for _=1,9 do surface.zoomOut.scripts.OnClick(surface.zoomOut) end; equal(s.zoomLevel,0)
    s.mm.Refresh(); equal(surface.zoomOut.alpha,.45); equal(surface.zoomIn.alpha,1)
    -- Zoom ao entrar: nível escolhido no capítulo, a cada entrada no mundo e troca de zona.
    assert(s.settings.Set("minimapZoomOnEnter","3")); s.fire("PLAYER_ENTERING_WORLD"); equal(s.zoomLevel,3)
    s.zoomLevel=0; s.fire("ZONE_CHANGED_NEW_AREA"); equal(s.zoomLevel,3)
end)

test("correio calendário coordenadas relógio e rótulo vêm do jogo e nada pessoal é gravado",function()
    local s=scene()
    local surface=s.mm.Surface()
    equal(surface.mail:IsShown(),false)
    s.mail=true; s.mm.Refresh(); equal(surface.mail:IsShown(),true)
    surface.mail.scripts.OnEnter(surface.mail)
    local tipText=table.concat(s.lines,"|")
    assert(tipText:find("Casa de Leilões",1,true) and tipText:find("Thalyra",1,true),tipText)
    -- Calendário: dia do mês e marca de convites pendentes.
    equal(surface.calendar.day.text,"13"); equal(surface.calendar.badge.shown,false)
    s.invites=2; s.mm.Refresh(); equal(surface.calendar.badge.shown,true)
    -- Coordenadas pelo mapa do jogo, inteiras ou com décimos (opção ou CVar coordsByTenths); traço em instância.
    s.mm.Refresh(); equal(surface.coords.text,"53, 43")
    s.cvars.coordsByTenths=true; s.mm.Refresh(); equal(surface.coords.text,"52.8, 43.0")
    assert(s.settings.Set("minimapCoordsFormat","integer")); s.mm.Refresh(); equal(surface.coords.text,"53, 43")
    s.secretY=true; s.mm.Refresh(); equal(surface.coords.text,"—"); s.secretY=false
    s.instance=true; s.mm.Refresh(); equal(surface.coords.text,"—")
    -- Relógio: GameTime_GetTime do jogo (hora local ou do reino, 24 h); formato fixo pela opção.
    equal(surface.clock.label.text,"21:09")
    -- Rótulo: zona, zoom e o que há por perto (vinhetas, sem jogadores).
    s.mm.SetNearbyForTest({"Raro da Fissura"})
    local label=s.mm.Label(); assert(label:find("Minimapa de Dornogal, zoom 2 de 6",1,true) and label:find("Raro da Fissura",1,true),label)
    surface.zone.scripts.OnEnter(surface.zone)
    assert(table.concat(s.lines,"|"):find("SANCTUARY_TERRITORY",1,true)==nil,"GlobalString crua na dica")
    -- Nada disso vai para o que é salvo.
    local saved=t.serialize(s.root)
    for _,secret in ipairs({"Thalyra","Casa de Leilões","Raro da Fissura"}) do assert(not saved:find(secret,1,true),"gravado: "..secret) end
end)

-- 0.26.2: na 0.26.1 o minimapa piscava um ponto amarelo com o personagem andando. Minimap:GetPingPosition() é relativa
-- ao jogador: um sinal antigo parado no mundo muda de posição relativa a cada passo, e cada leitura diferente virava um
-- sinal novo com ondas. Agora o sinal é só o nativo, desenhado pelo próprio Minimap.
test("personagem andando com um sinal antigo: nada do NerdWow pisca nem anima por cima do mapa",function()
    local s=scene()
    local surface=s.mm.Surface()
    -- Regiões do NerdWow por cima do mapa (sombra, aro, coordenadas e peças da borda), menos o brilho do aro, que gira
    -- por desenho no tema Nerdistórias.
    local function snapshot()
        local list={}
        for _,region in ipairs(s.r.regions) do
            local parent=region.parent
            if (parent==surface.over or parent and parent.parent==surface.orbit or parent==surface.orbit) and region~=surface.sweep then
                local p=region.points and region.points[1]
                list[#list+1]=table.concat({tostring(region.shown),tostring(region.alpha),tostring(region.width),tostring(region.height),
                    tostring(p and p[4]),tostring(p and p[5])},"|")
            end
        end
        return table.concat(list,";"),#list
    end
    -- Uma passagem do relógio antes: coordenadas e relógio entram na primeira (dados vivos, não o sinal).
    s.now=100; s.tick()
    local before,count=snapshot()
    assert(count>0,"nenhuma região por cima do mapa")
    for step=1,30 do
        -- Cada passo muda a posição relativa do sinal antigo.
        s.ping={.3-step*.01,.1+step*.005}; s.now=s.now+.3
        s.tick()
    end
    equal(s.pingReads,0)
    equal((snapshot()),before)
    equal(surface.over.pingName,nil); equal(surface.waves,nil); equal(s.mm.OnPing,nil); equal(s.mm.PollPing,nil)
    -- O sinal nativo fica a cargo do Minimap, que continua visível, opaco e acima de nenhum quadro do NerdWow que o cubra
    -- por inteiro (a sombra e o aro só escurecem a borda; medido nas texturas).
    assert((s.mm.Terrain()))
    assert(surface.over:GetFrameLevel()>s.r.env.Minimap:GetFrameLevel())
end)

-- 0.26.1: reproduz os dois defeitos da 0.26.0 no Retail. (1) ADDON_ACTION_FORBIDDEN: Initialize tentava
-- RegisterEvent("MINIMAP_PING") e, recusado, RegisterEventCallback (proibido para addon na 12.1.7). (2) Disco preto:
-- o Minimap trocava de pai e de nível (o jogo refaz o nível no SetParent) e ganhava escala sem nova volta de zoom, e a
-- camada do terreno ficava no tamanho antigo.
test("minimapa não registra evento restrito e mantém o terreno desenhado ao adotar mudar a escala e devolver",function()
    local s=scene()
    local map,surface=s.r.env.Minimap,s.mm.Surface()
    equal(#s.forbidden,0,table.concat(s.forbidden,", "))
    equal(s.events.events.MINIMAP_PING,nil)
    assert(s.terrainDrawn(),"terreno sem desenhar ao adotar: nível "..tostring(map.level)..", camada "..tostring(s.renderedAt).." x "..map:GetEffectiveScale())
    equal(map.fixedStrata,true); equal(map.fixedLevel,true)
    local ok,why,m=s.mm.Terrain(); assert(ok,table.concat(why,"; ")); equal(m.nativeLevel,3)
    -- Tamanho, escala da interface e tamanho do texto mudam a escala: a camada é refeita a cada vez.
    local renders=surface.renders
    assert(s.settings.Set("minimapSize",140)); assert(s.terrainDrawn(),"terreno no tamanho antigo depois de 140%")
    assert(s.settings.Set("interfaceScale",80)); assert(s.terrainDrawn(),"terreno na escala antiga depois de 80%")
    assert(s.mm.Surface().renders>renders)
    -- O zoom do jogador volta ao mesmo nível depois da volta.
    equal(s.zoomLevel,1)
    -- Reaplicar sem mudar a escala não mexe no zoom.
    renders=s.mm.Surface().renders; s.mm.Apply(); equal(s.mm.Surface().renders,renders)
    -- Desligado: devolvido ao MinimapContainer com estrato, nível e travas nativos, e o terreno desenhado lá.
    assert(s.settings.Set("minimapEnabled",false))
    equal(map.parent,s.r.env.MinimapCluster.MinimapContainer); equal(map.level,3); equal(map.strata,"LOW")
    equal(map.fixedStrata,false); equal(map.fixedLevel,false); assert(s.terrainDrawn(),"terreno sem desenhar ao devolver")
    -- A medida reprova o que a 0.26.0 fazia: nível trocado e camada na escala velha.
    local bad,list=s.n.MinimapFrame.Terrain({visible=true,alpha=1,strata="LOW",level=5,nativeStrata="LOW",nativeLevel=3,ground=true,
        renderScale=1,scale=.6})
    equal(bad,false); equal(#list,2)
    equal((s.n.MinimapFrame.Terrain({visible=true,alpha=1,ground=false,hybrid=true,canvas=true,renderScale=.5,scale=.5})),true)
    equal((s.n.MinimapFrame.Terrain({visible=true,alpha=1,ground=false,hybrid=false,renderScale=.5,scale=.5})),false)
end)

test("opções devolvem os nativos e o minimapa desligado volta exatamente ao da Blizzard",function()
    local s=scene()
    local env=s.r.env
    local cluster,map=env.MinimapCluster,env.Minimap
    -- Elemento do NerdWow desligado: o nativo equivalente volta (sem perder o acesso).
    assert(s.settings.Set("minimapZone",false))
    equal(cluster.ZoneTextButton:IsShown(),true); equal(cluster.ZoneTextButton.mouse,true)
    assert(s.settings.Set("minimapNatives","show"))
    for _,f in ipairs({cluster.Tracking.Button,env.GameTimeFrame,map.ZoomIn,env.AddonCompartmentFrame}) do equal(f.mouse,true) end
    assert(s.settings.Set("minimapNatives","hide")); equal(env.GameTimeFrame:IsShown(),false)
    -- Desligado: Minimap de volta ao MinimapContainer, no ponto, escala e nível originais; botão sem o desenho do aro.
    assert(s.settings.Set("minimapEnabled",false))
    equal(map.parent,cluster.MinimapContainer); equal(map.points[1][1],"CENTER"); equal(map.points[1][2],cluster.MinimapContainer)
    equal(map.scale,1); equal(s.mm.Surface().root:IsShown(),false); equal(s.mm.Rect(),nil)
    equal(env.GameTimeFrame.mouse,true); equal(s.skins[#s.skins],false)
    equal(cluster:IsMouseEnabled(),true); equal(cluster:IsMouseWheelEnabled(),true)
    equal(map.ZoomHitArea:IsMouseWheelEnabled(),true)
end)

test("replaced_off detecta a roda na área antiga e o OnUpdate de um nativo exposto",function()
    local s=scene()
    local env=s.r.env
    t.loadModule("Integration/ReplacedFrames.lua",s.n,env)
    local audit=s.n.ReplacedFrames.Audit
    env.GetMouseFoci=function() return {env.MinimapCluster} end
    local ok,detail=audit(); assert(ok,detail)
    env.MinimapCluster:EnableMouseWheel(true)
    ok,detail=audit(); equal(ok,false); assert(detail:find("MinimapCluster",1,true),detail)
    env.MinimapCluster:EnableMouseWheel(false)
    local coords=env.MinimapCluster.MinimapContainer.PlayerCoords
    coords:SetScript("OnUpdate",function() end); coords.shown=true
    ok,detail=audit(); equal(ok,false); assert(detail:find("OnUpdate",1,true),detail)
    coords:Hide(); equal(audit(),true)
end)

test("notificações ficam abaixo do minimapa e o acompanham quando ele muda de lugar tamanho e escala",function()
    local s=scene(1920,1080,{neighbors=true})
    for _,kind in ipairs({"quest","loot","whisper"}) do s.nui.Sample(kind) end
    local function check(label)
        s.nui.Layout()
        local mm,stack=s.mm.Rect(),s.nui.Surface().rect
        assert(stack.top>=mm.top+mm.height-.5,label..": pilha acima da base do minimapa")
        -- A pilha mantém a borda da peça mesmo com o rastreador presente.
        assert(math.abs(stack.right-mm.left-mm.width)<1,label..": borda direita divergente")
    end
    check("padrão")
    assert(s.settings.Set("minimapSize",150)); check("tamanho 150%")
    assert(s.settings.Set("interfaceScale",80)); check("escala 80%")
    s.profiles.SetPieces({minimap={x=-30,y=-20}}); check("peça movida")
end)

test("em combate nada muda até sair dele e a peça segue o perfil e o modo de edição",function()
    local s=scene()
    local map=s.r.env.Minimap
    local before=s.mm.Surface().layout.d
    s.combat=true; s.fire("PLAYER_REGEN_DISABLED")
    assert(s.settings.Set("minimapSize",150))
    equal(s.mm.Surface().layout.d,before); equal(s.mm.Surface().pending,true)
    assert(s.settings.Set("minimapEnabled",false)); equal(map.parent,s.mm.Surface().holder)
    s.combat=false; s.fire("PLAYER_REGEN_ENABLED")
    equal(map.parent,s.r.env.MinimapCluster.MinimapContainer)
    assert(s.settings.Set("minimapEnabled",true))
    assert(s.mm.Surface().layout.d>before*1.4,"tamanho não aplicado ao sair do combate")
    -- Posição do perfil (modo de edição): a peça e o retângulo das notificações andam juntos.
    local rect=s.mm.Rect()
    s.profiles.SetPieces({minimap={x=-10,y=-5}})
    local moved=s.mm.Rect(); assert(moved.left<rect.left and moved.top>rect.top,"peça não seguiu o perfil")
end)
