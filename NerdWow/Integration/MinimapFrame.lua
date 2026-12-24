local _,addon=...
-- Minimapa redesenhado (Roadmap 3.5, Dev/Minimapa.md). Desenho: .mmap de Identidade/tela-1-jogo.html (nerdwow.css
-- .mmap*, nerdwow.js buildMinimap). Regras puras: Interface/MinimapFrame.lua.
-- Caminho escolhido (pesquisa em Dev/Minimapa.md, código da Blizzard 12.1.7.71423):
--   * O mapa continua o próprio Minimap da Blizzard (blips, setas de missão na borda, sinal nativo, roda do mouse,
--     HybridMinimap). Ele entra no disco do NerdWow por SetParent/SetPoint, só fora de combate; o Minimap não é
--     protegido. O MinimapCluster conserva os encaixes do Modo de edição, mas perde toda a entrada de mouse.
--     Hide do sistema pode quebrar encaixes (EditModeSystemMixin:HideOverride); os indicadores não trocados ficam nativos.
--   * 0.26.1 (terreno preto na 0.26.0): como a Blizzard no Modo de edição (MinimapContainer:SetScale), a escala vai num
--     quadro-suporte e o Minimap fica em escala 1; estrato e nível do Minimap são travados nos nativos antes do
--     SetParent (o jogo não os refaz ao trocar de pai); e a cada escala nova o zoom dá uma volta a um nível vizinho, que
--     é o que faz o jogo refazer a camada do terreno no tamanho novo (o mesmo que o BasicMinimap faz na 12.x).
--   * Sinal: só o nativo, que o próprio Minimap desenha dentro do disco. MINIMAP_PING é CallbackEvent com HasRestrictions
--     na 12.1.7 (o RegisterEventCallback por addon é proibido, 0.26.1), e Minimap:GetPingPosition() é relativa ao jogador:
--     muda a cada passo e não diz quando há sinal novo (as ondas da 0.26.1 piscavam com o personagem andando). Por isso
--     as ondas do mockup não são reproduzidas (0.26.2, Dev/Minimapa.md).
--   * Os elementos trocados ficam escondidos (Hide), sem mouse nem roda, enquanto a peça equivalente está ligada.
--     "Visíveis" devolve os controles; desligar a peça devolve também a entrada do MinimapCluster.
--   * Nome da zona, calendário e relógio abrem pelas próprias funções da Blizzard por botões seguros
--     (SecureActionButtonTemplate, type1 "click" no botão nativo): ToggleWorldMap, o calendário e o TimeManager rodam
--     sem contaminação. Rastreamento e compartimento de addons abrem o menu da Blizzard (o mesmo gerador) no cursor;
--     zoom usa Minimap:SetZoom (não protegido).
--   * Layout, adoção e devolução aguardam o fim do combate. Se o jogo mostrar um controle trocado durante o combate,
--     só se volta a ocultá-lo quando a API confirma que o quadro pode mudar de estado e não é protegido.
-- Privacidade: remetentes do correio aparecem só na dica; nada é gravado.
local UI={}
addon.MinimapFrameUI=UI
local MF,Kit=addon.MinimapFrame,addon.Window.Kit
local ART=addon.BookArt
local st={ready=false,pending=false,adopted=false,native=nil,hidden={},rect=nil,
    mailTest=nil,coordsTest=nil,combat=false,renderScale=nil,renders=0}
local ui={}
local minimapButton
UI.SECURE={zone="NerdWowMinimapZone",calendar="NerdWowMinimapCalendar",clock="NerdWowMinimapClock"}

local function G(name) return rawget(_G,name) end
local function combat() local f=G("InCombatLockdown"); return st.combat or (f and f()==true) or false end
local function plain(value)
    if addon.DialogueAPI then return addon.DialogueAPI.Reader().Plain(value) end
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
local function readable(value)
    local check=G("issecretvalue")
    if check and check(value) then return nil end
    return value
end
local function safe(fn,stage)
    return function(...)
        local ok,fault=addon.DiagnosticAPI.Try(fn,...)
        if not ok then addon.DiagnosticAPI.Record("interface","minimap_failed",fault,{stage=stage}) end
        return ok
    end
end
local function units(width,height)
    local u=math.min(width,height*3440/1440)/100
    return u,math.min(width/1920,height/1080)
end
local function viewport()
    local d=addon.DiagnosticAPI.Dimensions(UIParent)
    return d.viewportWidth,d.viewportHeight
end
local function read(key) return st.settings and st.settings.Read(key) end
local function on(key) return read(key)~=false end
local function textScale() return (read("textSize") or 100)/100 end
local function theme()
    local preferences=st.settings.Get()
    local faction=addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))
    return addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),{faction=faction},addon.DialogueThemes.Fixed(preferences))
end
local function fx(t,name) return t[name] or t.glow end
-- 0.55.0 (REGRA OBRIGATÓRIA de 19/12/2026): coordenadas, relógio e rótulos passam pelo piso físico (FontAPI.Floor), também
-- com o minimapa encolhido para caber; devolve o tamanho aplicado, que mede as placas.
local function font(object,role,size,hex,alpha)
    size=addon.FontAPI.Floor(object,size)
    addon.FontAPI.Apply(object,role,size)
    object:SetShadowOffset(1,-1); object:SetShadowColor(0,0,0,1)
    if hex then Kit.ink(object,hex,alpha) end
    return size
end
-- Área de clique mínima dos controles (Typography.CLICK × corpo, também em 130%): o desenho não muda.
local function hit(frame,w,h) addon.FontAPI.HitArea(frame,w,h,textScale()*100) end
local function art(texture,name)
    local a=ART[name]
    if not a then texture:Hide(); return nil end
    texture:SetTexture(a.path); texture:SetTexCoord(0,a.u,0,a.v)
    return a
end
local function global(name,fallback) local value=G(name); return type(value)=="string" and value or fallback end

-- Peça ----------------------------------------------------------------------------------------------------------------
local function shows()
    return {zone=on("minimapZone"),tracking=on("minimapTracking"),calendar=on("minimapCalendar"),clock=on("minimapClock")}
end
local function bounds(width,height)
    local u=units(width,height)
    if not st.settings then return MF.Bounds(width,height,u,100) end
    return MF.Bounds(width,height,u,read("minimapSize"),shows(),textScale())
end
-- Retângulo de um frame em unidades do UIParent, origem no alto à esquerda.
local function frameRect(frame,height)
    if not frame or not frame.GetLeft or not (frame.IsVisible and frame:IsVisible()) then return nil end
    local left,top,right,bottom=plain(frame:GetLeft()),plain(frame:GetTop()),plain(frame:GetRight()),plain(frame:GetBottom())
    local scale,parent=plain(frame:GetEffectiveScale()),plain(UIParent:GetEffectiveScale())
    for _,v in ipairs({left,top,right,bottom,scale,parent}) do if type(v)~="number" or v~=v then return nil end end
    if parent<=0 or right<=left or top<=bottom then return nil end
    local k=scale/parent
    return {left=left*k,top=height-top*k,width=(right-left)*k,height=(top-bottom)*k}
end
-- O rastreador de objetivos e a faixa de bônus (UIWidgetBelowMinimapContainerFrame) ficam abaixo do MinimapCluster
-- no Modo de edição da Blizzard. A peça não desce sobre eles: a área termina no topo do que estiver abaixo dela na
-- mesma coluna, e Pieces.Place reduz a escala até caber (telas com escala de interface pequena).
UI.BELOW={"UIWidgetBelowMinimapContainerFrame","ObjectiveTrackerFrame"}
local function area(width,height)
    local base=bounds(width,height)
    local bottom=height
    for _,name in ipairs(UI.BELOW) do
        local r=frameRect(G(name),height)
        if r and r.top>=base.top and r.left<base.left+base.width and r.left+r.width>base.left then bottom=math.min(bottom,r.top) end
    end
    return {left=0,top=0,right=width,bottom=math.max(bottom,base.top+1)}
end
addon.Pieces.Register({id="minimap",title="Minimapa",chapter="map",anchor="TOPRIGHT",bounds=bounds,area=area,hideable=true})

-- Botões nativos trocados ---------------------------------------------------------------------------------------------
-- key: elemento do NerdWow que o substitui (o nativo só some quando o nosso está ligado); mouse: tira o clique.
local function natives()
    local list={}
    local cluster,map=G("MinimapCluster"),G("Minimap")
    local function add(key,frame,mouse,option) if frame then list[#list+1]={key=key,frame=frame,mouse=mouse,option=option} end end
    if cluster then
        add("cluster",cluster,true)
        add("container",cluster.MinimapContainer,true)
        add("zone",cluster.ZoneTextButton,true,"minimapZone")
        add("tracking",cluster.Tracking,true,"minimapTracking")
        if cluster.Tracking then add("trackingButton",cluster.Tracking.Button,true,"minimapTracking") end
        if cluster.IndicatorFrame then add("mail",cluster.IndicatorFrame.MailFrame,true,"minimapMail") end
        if cluster.MinimapContainer then add("coords",cluster.MinimapContainer.PlayerCoords,false,"minimapCoords") end
    end
    add("calendar",G("GameTimeFrame"),true,"minimapCalendar")
    add("clock",G("TimeManagerClockButton"),true,"minimapClock")
    add("compartment",G("AddonCompartmentFrame"),true,"minimapCompartment")
    if map then
        add("zoomHitArea",map.ZoomHitArea,true,"minimapZoomButtons")
        add("zoomIn",map.ZoomIn,true,"minimapZoomButtons"); add("zoomOut",map.ZoomOut,true,"minimapZoomButtons")
    end
    add("border",G("MinimapCompassTexture"),false)
    add("borderUnderlay",G("MinimapCompassTextureUnderlay"),false)
    return list
end
UI.Natives=natives
-- Só fora de combate. hide: lista de chaves a esconder (as outras voltam ao original).
local function input(frame,method)
    if frame[method] then return plain(frame[method](frame)) end
end
local function setInput(frame,method,value)
    if frame[method] and value~=nil then frame[method](frame,value) end
end
local watched={}
local function conceal(frame,saved)
    if combat() then
        if saved.wrapper or not frame.IsProtected or plain(frame:IsProtected())~=false
            or not frame.CanChangeProtectedState or plain(frame:CanChangeProtectedState())~=true then
            st.pending=true; return
        end
    end
    setInput(frame,"EnableMouse",false)
    setInput(frame,"EnableMouseWheel",false)
    if not saved.wrapper then
        saved.suppressing=true
        frame:Hide()
        saved.suppressing=nil
    end
end
local function wanted(entry,active)
    local wrapper=entry.key=="cluster" or entry.key=="container"
    return active and (wrapper or read("minimapNatives")~="show" and (entry.option==nil or on(entry.option))),wrapper
end
function UI.ReplacedTargets()
    local targets={}
    for _,entry in ipairs(natives()) do
        local want,wrapper=wanted(entry,st.adopted)
        if want then targets[entry.frame]={key=entry.key,wrapper=wrapper} end
    end
    return targets
end
local function applyNatives(active)
    for _,entry in ipairs(natives()) do
        local frame=entry.frame
        local want,wrapper=wanted(entry,active)
        local saved=st.hidden[frame]
        if want and not saved then
            saved={key=entry.key,wrapper=wrapper,shown=input(frame,"IsShown"),
                mouse=input(frame,"IsMouseEnabled"),motion=input(frame,"IsMouseMotionEnabled"),
                click=input(frame,"IsMouseClickEnabled"),wheel=input(frame,"IsMouseWheelEnabled")}
            st.hidden[frame]=saved
            -- UPDATE_BINDINGS no botão da zona só recompõe o texto da dica.
            -- O clique seguro não depende dele e a dica pode ser recomposta na volta.
            if entry.key=="zone" and frame.IsEventRegistered and frame.OnEvent
                and frame:IsEventRegistered("UPDATE_BINDINGS") then
                frame:UnregisterEvent("UPDATE_BINDINGS")
                saved.bindingsMuted=true
            end
            if not wrapper and not watched[frame] then
                local function requested(shown)
                    local state=st.hidden[frame]
                    if state and not state.suppressing then
                        state.shown=shown
                        if shown then safe(function() conceal(frame,state) end,"minimap_native_show")() end
                    end
                end
                -- Preserve também o estado pedido pela Blizzard enquanto o botão está oculto.
                if G("hooksecurefunc") then
                    hooksecurefunc(frame,"Show",addon.Performance.Wrap("MinimapFrame.hook.Show",function() requested(true) end))
                    hooksecurefunc(frame,"Hide",addon.Performance.Wrap("MinimapFrame.hook.Hide",function() requested(false) end))
                    hooksecurefunc(frame,"SetShown",addon.Performance.Wrap("MinimapFrame.hook.SetShown",function(_,shown) requested(shown==true) end))
                elseif frame.HookScript then
                    frame:HookScript("OnShow",addon.Performance.Wrap("MinimapFrame.OnShow",function() requested(true) end))
                end
                watched[frame]=true
            end
            conceal(frame,saved)
        elseif want then
            conceal(frame,saved)
        elseif not want and saved then
            saved.suppressing=true
            setInput(frame,"EnableMouse",saved.mouse)
            setInput(frame,"SetMouseMotionEnabled",saved.motion)
            setInput(frame,"SetMouseClickEnabled",saved.click)
            setInput(frame,"EnableMouseWheel",saved.wheel)
            if saved.bindingsMuted then
                frame:RegisterEvent("UPDATE_BINDINGS")
                frame:OnEvent("UPDATE_BINDINGS")
            end
            if not saved.wrapper then frame:SetShown(saved.shown==true) end
            st.hidden[frame]=nil
        end
    end
end

-- O Minimap da Blizzard no disco ---------------------------------------------------------------------------------------
local function flag(frame,method)
    if type(frame[method])~="function" then return nil end
    local ok,value=pcall(frame[method],frame)
    return ok and plain(value)==true or false
end
local function effectiveScale(frame)
    local value=frame and frame.GetEffectiveScale and plain(frame:GetEffectiveScale())
    return type(value)=="number" and value>0 and value or nil
end
-- Estrato e nível nativos travados (SetFixedFrameStrata/Level): ao trocar de pai, o jogo não os refaz.
local function lockLayers(map,native)
    if native.strata then map:SetFrameStrata(native.strata) end
    if native.level then map:SetFrameLevel(native.level) end
    if map.SetFixedFrameStrata then map:SetFixedFrameStrata(true) end
    if map.SetFixedFrameLevel then map:SetFixedFrameLevel(true) end
end
-- Camada do terreno no tamanho novo: o jogo só a refaz quando o zoom muda. Ida a um nível vizinho e volta ao mesmo.
local function refreshRender(map)
    local level=plain(map:GetZoom()) or 0
    local levels=plain(map:GetZoomLevels()) or 1
    if levels>=2 then
        map:SetZoom(level>0 and level-1 or level+1)
        map:SetZoom(level)
    end
    st.renderScale=effectiveScale(map)
    st.renders=st.renders+1
end
local function adopt(scale)
    local map=G("Minimap")
    if not map then return false end
    if not st.native then
        local points={}
        for index=1,map:GetNumPoints() do points[index]={map:GetPoint(index)} end
        st.native={parent=map:GetParent(),points=points,scale=plain(map:GetScale()) or 1,level=plain(map:GetFrameLevel()),
            strata=plain(map:GetFrameStrata()),fixedStrata=flag(map,"HasFixedFrameStrata"),fixedLevel=flag(map,"HasFixedFrameLevel")}
    end
    lockLayers(map,st.native)
    if map:GetParent()~=ui.holder then map:SetParent(ui.holder) end
    map:ClearAllPoints(); map:SetPoint("CENTER",ui.holder,"CENTER",0,0)
    if plain(map:GetScale())~=st.native.scale then map:SetScale(st.native.scale) end
    ui.holder:SetScale(scale)
    st.adopted=true
    local now=effectiveScale(map)
    if not st.renderScale or not now or math.abs(now-st.renderScale)>1e-4 then refreshRender(map) end
    return true
end
local function release()
    if combat() then st.pending=true; return end
    applyNatives(false)
    if minimapButton and minimapButton.Skin then minimapButton.Skin(nil) end
    local map,native=G("Minimap"),st.native
    if st.adopted and map and native then
        map:SetParent(native.parent)
        map:ClearAllPoints()
        for _,point in ipairs(native.points) do map:SetPoint(unpack(point)) end
        map:SetScale(native.scale)
        if map.SetFixedFrameStrata then map:SetFixedFrameStrata(native.fixedStrata==true) end
        if map.SetFixedFrameLevel then map:SetFixedFrameLevel(native.fixedLevel==true) end
        if native.strata then map:SetFrameStrata(native.strata) end
        if native.level then map:SetFrameLevel(native.level) end
        st.renderScale=nil
        refreshRender(map)
    end
    st.adopted=false; st.native=nil
end

-- Dados do jogo -----------------------------------------------------------------------------------------------------
local function zoneInfo()
    if st.shotFixture then return {text="Distrito dos Anões",zone="Altaforja",kind="friendly"} end
    local pvp=G("C_PvP")
    local kind,_,faction
    if pvp and pvp.GetZonePVPInfo then local ok,a,b,c=pcall(pvp.GetZonePVPInfo); if ok then kind,_,faction=readable(a),b,readable(c) end end
    local text=G("GetMinimapZoneText") and readable(GetMinimapZoneText())
    local zone=G("GetZoneText") and readable(GetZoneText())
    local sub=G("GetSubZoneText") and readable(GetSubZoneText())
    return {text=type(text)=="string" and text or zone or "",zone=zone,sub=sub~=zone and sub or nil,kind=kind,faction=faction}
end
local function zoomState()
    local map=G("Minimap")
    if not map or not map.GetZoom then return 0,1 end
    return plain(map:GetZoom()) or 0,plain(map:GetZoomLevels()) or 1
end
local function playerCoords()
    if st.coordsTest~=nil then if st.coordsTest==false then return nil end; return st.coordsTest.x,st.coordsTest.y end
    local map=G("C_Map")
    if not map or not map.GetBestMapForUnit then return nil end
    local ok,id=pcall(map.GetBestMapForUnit,"player")
    id=ok and readable(id)
    if type(id)~="number" then return nil end
    local okPos,pos=pcall(map.GetPlayerMapPosition,id,"player")
    if not okPos then return nil end
    pos=readable(pos)
    if type(pos)~="table" then return nil end
    -- Vector2DMixin:GetXY lê exatamente estes campos. Não encaminhe o vetor ao mixin compartilhado.
    local x,y=readable(rawget(pos,"x")),readable(rawget(pos,"y"))
    if type(x)=="number" and type(y)=="number" then return x,y end
end
local function cvar(name)
    local f=G("GetCVarBool")
    if not f then return nil end
    local ok,value=pcall(f,name)
    return ok and value or nil
end
local function coordsText()
    local mode=read("minimapCoordsFormat") or "game"
    local tenths=mode=="tenths" or (mode=="game" and cvar("coordsByTenths")==true)
    local x,y=playerCoords()
    return MF.Coords(x,y,tenths,{tenths=global("MINIMAP_PLAYER_COORDS","%.1f, %.1f"),integer=global("MINIMAP_PLAYER_COORDS_INTEGER","%d, %d")})
end
local function clockText()
    if st.shotFixture then return "12:34" end
    local mode=read("minimapClockFormat") or "game"
    if mode=="game" and G("GameTime_GetTime") then
        local ok,text=pcall(GameTime_GetTime,false)
        if ok and type(text)=="string" then return text end
        mode=cvar("timeMgrUseMilitaryTime") and "24" or "12"
    end
    local hour,minute
    if cvar("timeMgrUseLocalTime")~=false and G("date") then hour,minute=tonumber(date("%H")),tonumber(date("%M"))
    elseif G("GetGameTime") then hour,minute=GetGameTime() end
    return MF.ClockText(hour,minute,mode=="game" and "24" or mode,
        {h24=global("TIMEMANAGER_TICKER_24HOUR","%02d:%02d"),h12=global("TIMEMANAGER_TICKER_12HOUR","%d:%02d")}) or ""
end
local function today()
    local dt=G("C_DateAndTime")
    if dt and dt.GetCurrentCalendarTime then local ok,value=pcall(dt.GetCurrentCalendarTime); if ok and type(value)=="table" then return value end end
    if G("date") then return {monthDay=tonumber(date("%d")),month=tonumber(date("%m")),year=tonumber(date("%Y"))} end
    return {}
end
local function pendingInvites()
    local cal=G("C_Calendar")
    if not cal or not cal.GetNumPendingInvites then return 0 end
    local ok,count=pcall(cal.GetNumPendingInvites)
    return ok and tonumber(readable(count)) or 0
end
local function hasMail()
    if st.mailTest~=nil then return st.mailTest~=false end
    local f=G("HasNewMail")
    return f and readable(f())==true or false
end
local function compartmentCount()
    local f=G("AddonCompartmentFrame")
    return f and type(f.registeredAddons)=="table" and #f.registeredAddons or 0
end
-- Por perto: vinhetas do minimapa (raros, tesouros, eventos), nunca jogadores.
local function nearby()
    local v=G("C_VignetteInfo")
    if st.nearbyTest then return st.nearbyTest end
    if not v or not v.GetVignettes then return {} end
    local list={}
    local ok,guids=pcall(v.GetVignettes)
    if not ok or type(guids)~="table" then return list end
    for _,guid in ipairs(guids) do
        local okInfo,info=pcall(v.GetVignetteInfo,guid)
        if okInfo and type(info)=="table" and readable(info.onMinimap)==true then
            local name=readable(info.name)
            if type(name)=="string" then list[#list+1]=name end
        end
        if #list>=4 then break end
    end
    return list
end
function UI.Label()
    local zone=zoneInfo()
    local level,levels=zoomState()
    return MF.Label(zone.text,level,levels,nearby())
end

-- Menus do jogo no cursor: o mesmo gerador do botão nativo (rastreamento e compartimento de addons).
local function nativeMenu(owner,dropdown)
    local menu=G("MenuUtil")
    if not dropdown or type(dropdown.menuGenerator)~="function" or not menu or not menu.CreateContextMenu then return false end
    menu.CreateContextMenu(owner,dropdown.menuGenerator)
    return true
end
function UI.OpenTracking(owner)
    local cluster=G("MinimapCluster")
    return nativeMenu(owner or ui.tracking,cluster and cluster.Tracking and cluster.Tracking.Button)
end
function UI.OpenCompartment(owner) return nativeMenu(owner or ui.compartment,G("AddonCompartmentFrame")) end
function UI.Zoom(delta)
    local map=G("Minimap")
    if not map or not map.SetZoom then return nil end
    local level,levels=zoomState()
    local target=MF.Zoom(level,levels,delta)
    if target~=level then
        map:SetZoom(target)
        local sound=G("SOUNDKIT")
        if sound and G("PlaySound") then pcall(PlaySound,delta>0 and sound.IG_MINIMAP_ZOOM_IN or sound.IG_MINIMAP_ZOOM_OUT) end
    end
    UI.Refresh()
    return target
end

-- Dicas -----------------------------------------------------------------------------------------------------------------
local function tip(owner,anchor)
    GameTooltip:SetOwner(owner,anchor or "ANCHOR_LEFT")
end
local function zoneTip(owner)
    local z=zoneInfo()
    tip(owner)
    GameTooltip:AddLine(z.zone or z.text,1,1,1)
    local line=MF.TERRITORY_TIP[z.kind or ""]
    local color=MF.ZoneColor(z.kind)
    if z.sub then GameTooltip:AddLine(z.sub,color[1],color[2],color[3]) end
    if line then
        local text=global(line[1],nil)
        if text and line[3] then text=(z.faction and z.faction~="") and string.format(text,z.faction) or nil end
        if text then GameTooltip:AddLine(text,line[2][1],line[2][2],line[2][3]) end
    end
    GameTooltip:AddLine(UI.Label(),.8,.8,.8,true)
    local hint=G("MicroButtonTooltipText") and G("WORLDMAP_BUTTON") and MicroButtonTooltipText(WORLDMAP_BUTTON,"TOGGLEWORLDMAP")
    GameTooltip:AddLine(hint or "Clique: abrir o mapa",1,.82,0)
    GameTooltip:Show()
end
local function calendarTip(owner)
    tip(owner,"ANCHOR_BOTTOMLEFT")
    local d=today()
    GameTooltip:AddLine(global("CALENDAR","Calendário"),1,1,1)
    if d.monthDay and d.month and d.year then GameTooltip:AddLine(string.format("%02d/%02d/%04d",d.monthDay,d.month,d.year),.85,.85,.85) end
    if pendingInvites()>0 then GameTooltip:AddLine(global("GAMETIME_TOOLTIP_CALENDAR_INVITES","Há convites pendentes no calendário."),.4,1,.4,true) end
    GameTooltip:AddLine(global("GAMETIME_TOOLTIP_TOGGLE_CALENDAR","Clique para abrir o calendário."),1,.82,0,true)
    GameTooltip:Show()
end
local function clockTip(owner)
    tip(owner,"ANCHOR_BOTTOMLEFT")
    if G("GameTime_UpdateTooltip") then pcall(GameTime_UpdateTooltip) else GameTooltip:AddLine(clockText(),1,1,1) end
    GameTooltip:AddLine(G("TimeManagerClockButton") and "Clique: cronômetro e alarme" or "O relógio do jogo ainda não carregou.",1,.82,0,true)
    GameTooltip:Show()
end
local function mailTip(owner)
    tip(owner,"ANCHOR_BOTTOMLEFT")
    local senders
    if type(st.mailTest)=="table" then senders=st.mailTest
    elseif G("GetLatestThreeSenders") then senders={GetLatestThreeSenders()} else senders={} end
    local list={}
    for _,name in ipairs(senders) do name=readable(name); if type(name)=="string" and name~="" then list[#list+1]=name end end
    local header=#list>=1 and global("HAVE_MAIL_FROM","Correio novo de:") or global("HAVE_MAIL","Você tem correio novo!")
    if G("FormatUnreadMailTooltip") and st.mailTest==nil then
        pcall(FormatUnreadMailTooltip,GameTooltip,header,list)
    else
        GameTooltip:AddLine(header,1,1,1)
        for _,name in ipairs(list) do GameTooltip:AddLine(name,.9,.9,.9) end
    end
    GameTooltip:Show()
end
local function plainTip(owner,title,text)
    tip(owner)
    GameTooltip:AddLine(title,1,1,1)
    if text then GameTooltip:AddLine(text,.85,.85,.85,true) end
    GameTooltip:Show()
end
local function hideTip(owner) if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end end

-- Quadros -----------------------------------------------------------------------------------------------------------
-- Botão redondo (.mmap-b): fundo em degradê, aro de metal e brilho ao passar o mouse.
local function roundButton(parent,name,template)
    local b=CreateFrame("Button",name,parent,template)
    b:RegisterForClicks("LeftButtonUp")
    b.plate=Kit.roundRect(b,"BACKGROUND",0,1)
    b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1")
    b.icon=Kit.texture(b,"ARTWORK",0)
    b.hl=Kit.texture(b,"HIGHLIGHT",0,"soft"); b.hl:SetBlendMode("ADD")
    return b
end
local function paintRound(b,size,t,icon,hex)
    b:SetSize(size,size)
    b.plate.Place(0,0,size,size,size/2)
    b.plate.Color(Kit.mix(t.glow,.3,"2a2436"),1,"0c0a12",1)
    b.edge.Place(0,0,size,size,size/2,math.max(1,size*.06)); b.edge.Color(t.metal,1)
    if icon then
        if art(b.icon,icon) then b.icon:Show(); Kit.anchor(b.icon,b,size*.19,size*.19,size*.62,size*.62); Kit.tint(b.icon,hex or t.metalHi or t.metal,1) end
    else b.icon:Hide() end
    Kit.anchor(b.hl,b,-size*.2,-size*.2,size*1.4,size*1.4); Kit.tint(b.hl,t.glow,.35)
end
local function hook(frame,enter,leave)
    frame:SetScript("OnEnter",function(self) safe(enter,"minimap_tip")(self) end)
    frame:SetScript("OnLeave",function(self) hideTip(self); if leave then leave(self) end end)
end
local function build()
    if ui.root then return end
    local root=CreateFrame("Frame","NerdWowMinimap",UIParent)
    root:SetFrameStrata("LOW"); root:SetFrameLevel(2); root:Hide(); root:EnableMouse(false)
    ui.root=root
    -- Faixa do alto (.mmap-head): placa em pílula com rastreamento, nome da zona e calendário.
    local head=CreateFrame("Frame",nil,root); head:SetFrameLevel(root:GetFrameLevel()+20); ui.head=head
    head.bg=Kit.roundRect(head,"BACKGROUND",0,1); head.edge=Kit.ringRect(head,"BORDER",0,"ring9_1")
    ui.tracking=roundButton(head)
    ui.tracking:SetScript("OnClick",function(self) safe(function() hideTip(self); UI.OpenTracking(self) end,"minimap_tracking")() end)
    hook(ui.tracking,function(self) plainTip(self,global("TRACKING","Rastreamento"),"Clique: o menu de rastreamento do jogo.") end)
    ui.zone=CreateFrame("Button",UI.SECURE.zone,head,"SecureActionButtonTemplate"); ui.zone:RegisterForClicks("LeftButtonUp")
    ui.zone.label=ui.zone:CreateFontString(nil,"OVERLAY","GameFontNormal"); ui.zone.label:SetWordWrap(false); ui.zone.label:SetJustifyH("CENTER")
    ui.zone.hl=Kit.texture(ui.zone,"HIGHLIGHT",0,"soft"); ui.zone.hl:SetBlendMode("ADD")
    hook(ui.zone,zoneTip)
    ui.calendar=roundButton(head,UI.SECURE.calendar,"SecureActionButtonTemplate")
    ui.calendar.page=Kit.roundRect(ui.calendar,"ARTWORK",1,2)
    ui.calendar.day=ui.calendar:CreateFontString(nil,"OVERLAY","GameFontNormal")
    ui.calendar.badge=Kit.texture(ui.calendar,"OVERLAY",2,"disk")
    hook(ui.calendar,calendarTip)
    -- Disco: o Minimap da Blizzard entra aqui; por cima, a sombra, o aro, as coordenadas, as ondas e as peças da borda.
    local disc=CreateFrame("Frame",nil,root); disc:SetFrameLevel(root:GetFrameLevel()+2); ui.disc=disc
    -- Suporte do Minimap (o papel do MinimapContainer): leva a escala do disco; o Minimap dentro dele fica em escala 1.
    local holder=CreateFrame("Frame",nil,disc); holder:EnableMouse(false); holder:SetPoint("CENTER",disc,"CENTER",0,0); ui.holder=holder
    local over=CreateFrame("Frame",nil,disc); ui.over=over; over:EnableMouse(false)
    over.shade=Kit.texture(over,"BACKGROUND",0,"mmShade")
    over.rim=Kit.texture(over,"BORDER",0)
    over.sweep=Kit.texture(over,"BORDER",1,"mmSweep"); over.sweep:SetBlendMode("ADD")
    over.coordsBg=Kit.roundRect(over,"ARTWORK",0,1)
    over.coords=over:CreateFontString(nil,"OVERLAY","GameFontNormal"); over.coords:SetWordWrap(false); over.coords:SetJustifyH("CENTER")
    local orbit=CreateFrame("Frame",nil,disc); ui.orbit=orbit; orbit:EnableMouse(false)
    ui.zoomIn=roundButton(orbit); ui.zoomIn.sign=ui.zoomIn:CreateFontString(nil,"OVERLAY","GameFontNormal")
    ui.zoomOut=roundButton(orbit); ui.zoomOut.sign=ui.zoomOut:CreateFontString(nil,"OVERLAY","GameFontNormal")
    ui.zoomIn:SetScript("OnClick",function() safe(UI.Zoom,"minimap_zoom")(1) end)
    ui.zoomOut:SetScript("OnClick",function() safe(UI.Zoom,"minimap_zoom")(-1) end)
    hook(ui.zoomIn,function(self) plainTip(self,global("ZOOM_IN","Aproximar"),"Também pela roda do mouse no mapa.") end)
    hook(ui.zoomOut,function(self) plainTip(self,global("ZOOM_OUT","Afastar"),"Também pela roda do mouse no mapa.") end)
    ui.mail=roundButton(orbit); ui.mail:EnableMouse(true); ui.mail:SetScript("OnClick",nil)
    ui.mail.badge=Kit.texture(ui.mail,"OVERLAY",1,"disk"); ui.mail.glow=Kit.texture(ui.mail,"OVERLAY",0,"soft"); ui.mail.glow:SetBlendMode("ADD")
    hook(ui.mail,mailTip)
    ui.compartment=roundButton(orbit); ui.compartment.count=ui.compartment:CreateFontString(nil,"OVERLAY","GameFontNormal")
    ui.compartment:SetScript("OnClick",function(self) safe(function() hideTip(self); UI.OpenCompartment(self) end,"minimap_compartment")() end)
    hook(ui.compartment,function(self) plainTip(self,global("ADDONS","Addons"),"Clique: o compartimento de addons do jogo.") end)
    -- Relógio (.mmap-clock): placa em pílula abaixo do disco.
    ui.clock=CreateFrame("Button",UI.SECURE.clock,root,"SecureActionButtonTemplate"); ui.clock:RegisterForClicks("LeftButtonUp")
    ui.clock:SetFrameLevel(root:GetFrameLevel()+20)
    ui.clock.bg=Kit.roundRect(ui.clock,"BACKGROUND",0,1); ui.clock.edge=Kit.ringRect(ui.clock,"BORDER",0,"ring9_1")
    ui.clock.label=ui.clock:CreateFontString(nil,"OVERLAY","GameFontNormal"); ui.clock.label:SetWordWrap(false)
    ui.clock.hl=Kit.texture(ui.clock,"HIGHLIGHT",0,"soft"); ui.clock.hl:SetBlendMode("ADD")
    hook(ui.clock,clockTip)
end
local function secureTarget(button,frame)
    if combat() then return end
    if frame then button:SetAttribute("type1","click"); button:SetAttribute("clickbutton",frame)
    else button:SetAttribute("type1",nil); button:SetAttribute("clickbutton",nil) end
    button.target=frame
end

-- Desenho -------------------------------------------------------------------------------------------------------------
-- Placa em pílula (.mmap-head e .mmap-clock): vidro no Nerdistórias (cover a 72% e fio fx2), couro com aro de metal
-- nos temas opacos. alpha: opacidade da peça (só no fundo).
local function plate(o,w,h,t,alpha)
    o.bg.Place(0,0,w,h,h/2)
    if t.glass then o.bg.Color(t.cover1,.72*alpha,t.cover2,.72*alpha) else o.bg.Color(t.cover1,math.max(.86,t.cover1Alpha or 1)*alpha,t.cover2,math.max(.92,t.cover2Alpha or 1)*alpha) end
    o.edge.Place(0,0,w,h,h/2,1); o.edge.Color(t.glass and fx(t,"fx2") or t.metal,t.glass and .6 or 1)
end
local function zoneColor()
    local color=MF.ZoneColor(zoneInfo().kind)
    return string.format("%02x%02x%02x",math.floor(color[1]*255+.5),math.floor(color[2]*255+.5),math.floor(color[3]*255+.5))
end
local function paintSkin(L,t,scale)
    if not minimapButton or not minimapButton.Skin then return end
    local size=L.disc.addon/scale
    minimapButton.Skin({size=size,edge=MF.ORBIT*L.u/scale,Hit=function(b,side) hit(b,side,side) end,Paint=function(b)
        b.skinParts=b.skinParts or {}
        local p=b.skinParts
        if not p.plate then
            p.plate=b:CreateTexture(nil,"BACKGROUND",nil,1); p.edge=b:CreateTexture(nil,"BORDER",nil,1)
            p.crest=b:CreateTexture(nil,"ARTWORK",nil,1)
        end
        art(p.plate,"disk"); p.plate:SetAllPoints(b); Kit.vertical(p.plate,Kit.mix(t.glow,.3,"2a2436"),1,"0c0a12",1)
        art(p.edge,Kit.Ring(math.max(1,size*.06),size/2)); p.edge:SetAllPoints(b); Kit.tint(p.edge,t.metal,1)
        local crest=art(p.crest,"crestNerdistorias")
        if crest then
            local ratio=crest.ratio or 1
            local w,h=size*.86,size*.86
            if ratio>1 then h=w/ratio else w=h*ratio end
            p.crest:ClearAllPoints(); p.crest:SetPoint("CENTER",b,"CENTER",0,0); p.crest:SetSize(w,h)
        end
    end})
end
local function refreshCoords()
    local L=st.L
    if not L or not ui.root:IsShown() then return end
    local text=coordsText()
    if st.coordsText==text then return end
    st.coordsText=text
    ui.over.coords:SetText(text)
    ui.over.coords:SetShown(on("minimapCoords")); ui.over.coordsBg.SetShown(on("minimapCoords"))
    if on("minimapCoords") then
        local size=st.coordsFont or L.fonts.coords
        local w=(ui.over.coords:GetUnboundedStringWidth() or 0)+1.1*size
        local h=size*1.45
        ui.over.coordsBg.Place((L.d-w)/2,L.d*.92-h,w,h,h/2); ui.over.coordsBg.Color("000000",.55)
        Kit.anchor(ui.over.coords,ui.over,(L.d-w)/2,L.d*.92-h,w,h)
    end
end
-- O relógio e o calendário mudam sem evento. O aro gira no motor, sem callback Lua.
local function periodic()
    if st.L.clock.shown then
        local value=clockText()
        if value and value~=st.clockText then ui.clock.label:SetText(value); st.clockText=value end
    end
    if on("minimapCalendar") then ui.calendar.day:SetText(tostring(MF.Day(today()) or "")) end
    local count=on("minimapCompartment") and compartmentCount() or 0
    ui.compartment:SetShown(count>0)
    ui.compartment.count:SetText(tostring(count))
end
local function refreshLive()
    local L,t=st.L,st.theme
    if not L or not t or not ui.root:IsShown() then return end
    -- Nome da zona, na cor do território.
    if L.head.shown and on("minimapZone") then
        local z=zoneInfo()
        local label,text=ui.zone.label,z.text or ""
        local width=label:GetWidth()
        if st.zoneText~=text or st.zoneWidth~=width then
            st.zoneText,st.zoneWidth=text,width
            label:SetText(text)
            while width>0 and #text>0 and label:GetUnboundedStringWidth()>width do
                text=text:gsub("[%z\1-\127\194-\244][\128-\191]*$",""):gsub("%s+$","")
                label:SetText(text.."…")
            end
        end
        Kit.ink(ui.zone.label,zoneColor(),1)
    end
    -- Calendário: dia do mês e convites pendentes.
    periodic()
    ui.calendar.badge:SetShown(on("minimapCalendar") and pendingInvites()>0)
    -- Zoom: botões apagados nos limites.
    local level,levels=zoomState()
    ui.zoomIn:SetAlpha(level>=levels-1 and .45 or 1); ui.zoomOut:SetAlpha(level<=0 and .45 or 1)
    -- Correio.
    ui.mail:SetShown(on("minimapMail") and hasMail())
    refreshCoords()
end
local function draw(L,t,alpha)
    local u,w=L.u,L.width
    local textSize=textScale()
    -- Faixa.
    local head=L.head
    ui.head:SetShown(head.shown)
    if head.shown then
        Kit.anchor(ui.head,ui.root,head.left,head.top,head.width,head.height)
        plate(ui.head,head.width,head.height,t,alpha)
        local b,pad=head.button,head.pad
        local y=(head.height-b)/2
        paintRound(ui.tracking,b,t,"icon_mp_track"); Kit.anchor(ui.tracking,ui.head,pad,y,b,b); ui.tracking:SetShown(on("minimapTracking"))
        paintRound(ui.calendar,b,t,nil); Kit.anchor(ui.calendar,ui.head,head.width-pad-b,y,b,b); ui.calendar:SetShown(on("minimapCalendar"))
        hit(ui.tracking,b,b); hit(ui.calendar,b,b)
        -- Folhinha do calendário (.mmap-cal b): 56% do botão, faixa vermelha em 30% e o dia em marrom escuro.
        local cs=b*.56
        ui.calendar.page.Place((b-cs)/2,(b-cs)/2,cs,cs,cs*.14,nil,nil,{.3})
        ui.calendar.page.Stops({{0,"c83a2a",1},{.3,"c83a2a",1},{.3001,"f6ecd2",1},{1,"f6ecd2",1}})
        font(ui.calendar.day,"winRow",.36*u*textSize,"2a1a0a")
        ui.calendar.day:SetShadowOffset(0,0)
        ui.calendar.day:ClearAllPoints(); ui.calendar.day:SetPoint("BOTTOM",ui.calendar,"BOTTOM",0,(b-cs)/2+cs*.06)
        local bs=b*.32
        Kit.anchor(ui.calendar.badge,ui.calendar,b-bs*.9,-bs*.1,bs,bs); Kit.tint(ui.calendar.badge,"ffc21a",1)
        local zoneLeft=pad+(on("minimapTracking") and b+.12*u or .3*u)
        local zoneRight=head.width-pad-(on("minimapCalendar") and b+.12*u or .3*u)
        Kit.anchor(ui.zone,ui.head,zoneLeft,0,zoneRight-zoneLeft,head.height); ui.zone:SetShown(on("minimapZone"))
        hit(ui.zone,zoneRight-zoneLeft,head.height)
        font(ui.zone.label,"winTitle",L.fonts.zone,zoneColor())
        Kit.anchor(ui.zone.label,ui.zone,0,0,zoneRight-zoneLeft,head.height)
        Kit.anchor(ui.zone.hl,ui.zone,0,0,zoneRight-zoneLeft,head.height); Kit.tint(ui.zone.hl,t.glow,.18)
    end
    -- Disco.
    local disc=L.disc
    Kit.anchor(ui.disc,ui.root,disc.left,disc.top,L.d,L.d)
    ui.over:SetAllPoints(ui.disc); ui.orbit:SetAllPoints(ui.disc)
    local map=G("Minimap")
    -- O Minimap guarda o tamanho nativo (198); o suporte leva a escala do disco, o Minimap não muda de tamanho nem de escala.
    if not st.nativeSize then local size=map and plain(map:GetWidth()); st.nativeSize=type(size)=="number" and size>0 and size or 198 end
    local scale=L.d/st.nativeSize
    ui.holder:SetSize(st.nativeSize,st.nativeSize)
    adopt(scale)
    -- Por cima do Minimap (nível nativo travado): sombra, aro, coordenadas e ondas; peças da borda acima delas.
    local base=map and map:GetFrameLevel() or ui.disc:GetFrameLevel()+1
    ui.over:SetFrameLevel(base+3); ui.orbit:SetFrameLevel(base+10)
    -- box da arte = diâmetro do disco na textura de 256 (o aro usa a mesma regra com 240).
    local shade=ART.mmShade
    local ss=L.d*256/(shade and shade.box or 256)
    Kit.anchor(ui.over.shade,ui.over,(L.d-ss)/2,(L.d-ss)/2,ss,ss)
    local rimArt=art(ui.over.rim,"mmRim_"..(t.key or "neutral")) or art(ui.over.rim,"mmRim_neutral")
    local rs=disc.rim*256/240
    Kit.anchor(ui.over.rim,ui.over,(L.d-rs)/2,(L.d-rs)/2,rs,rs); ui.over.rim:SetVertexColor(1,1,1,1); ui.over.rim:SetShown(rimArt~=nil)
    Kit.anchor(ui.over.sweep,ui.over,(L.d-rs)/2,(L.d-rs)/2,rs,rs); ui.over.sweep:SetShown(t.glass==true)
    st.coordsFont=font(ui.over.coords,"winCode",L.fonts.coords,"fff4d4")
    -- Peças da borda (.mmap-orbit).
    local function place(b,angle,size)
        local ox,oy=MF.Orbit(angle,disc.orbit)
        Kit.anchor(b,ui.orbit,L.d/2+ox-size/2,L.d/2-oy-size/2,size,size)
    end
    local bs=disc.button
    paintRound(ui.zoomIn,bs,t,nil); paintRound(ui.zoomOut,bs,t,nil)
    for b,sign in pairs({[ui.zoomIn]="+",[ui.zoomOut]="−"}) do
        font(b.sign,"winTitle",.62*u*textSize,t.ink); b.sign:SetText(sign); b.sign:ClearAllPoints(); b.sign:SetPoint("CENTER",b,"CENTER",0,0)
    end
    place(ui.zoomIn,MF.ANGLES.zoomIn,bs); place(ui.zoomOut,MF.ANGLES.zoomOut,bs)
    for _,b in ipairs({ui.zoomIn,ui.zoomOut,ui.mail,ui.compartment}) do hit(b,bs,bs) end
    ui.zoomIn:SetShown(on("minimapZoomButtons")); ui.zoomOut:SetShown(on("minimapZoomButtons"))
    paintRound(ui.mail,bs,t,"icon_mp_mail","f6f1de"); place(ui.mail,MF.ANGLES.mail,bs)
    local ms=bs*.28
    Kit.anchor(ui.mail.badge,ui.mail,bs-ms-bs*.04,bs*.04,ms,ms); Kit.tint(ui.mail.badge,"ffc21a",1)
    Kit.anchor(ui.mail.glow,ui.mail,bs-ms*2,-ms*.5,ms*2.4,ms*2.4); Kit.tint(ui.mail.glow,"ffd24a",.6)
    paintRound(ui.compartment,bs,t,nil); place(ui.compartment,MF.ANGLES.compartment,bs)
    font(ui.compartment.count,"winRow",.42*u*textSize,t.ink); ui.compartment.count:ClearAllPoints(); ui.compartment.count:SetPoint("CENTER",ui.compartment,"CENTER",0,0)
    paintSkin(L,t,scale)
    -- Relógio.
    ui.clock:SetShown(L.clock.shown)
    if L.clock.shown then
        local cf=font(ui.clock.label,"winTitle",L.fonts.clock,t.ink)
        ui.clock.label:SetText(clockText())
        local ch=math.max(L.clock.height,cf*1.4)
        local cw=math.max(2.4*u,(ui.clock.label:GetUnboundedStringWidth() or 0)+2*L.clock.padX)
        Kit.anchor(ui.clock,ui.root,(w-cw)/2,L.clock.top,cw,ch)
        plate(ui.clock,cw,ch,t,alpha)
        Kit.anchor(ui.clock.label,ui.clock,0,0,cw,ch)
        Kit.anchor(ui.clock.hl,ui.clock,0,0,cw,ch); Kit.tint(ui.clock.hl,t.glow,.18)
        hit(ui.clock,cw,ch)
    end
    -- Botões seguros: só fora de combate (draw só roda fora dele).
    local cluster=G("MinimapCluster")
    secureTarget(ui.zone,cluster and cluster.ZoneTextButton)
    secureTarget(ui.calendar,G("GameTimeFrame"))
    secureTarget(ui.clock,G("TimeManagerClockButton"))
end

-- Aplicação -----------------------------------------------------------------------------------------------------------
-- Lugar e desenho da peça com as preferências de agora; nil quando desligada ou escondida.
local function plan(width,height)
    local enabled=on("minimapEnabled") and G("Minimap")~=nil
    local placed=enabled and addon.Pieces.Place("minimap",width,height,addon.FontAPI.Scale(read("textSize")),
        st.pieces and st.pieces() or {},{scale=read("interfaceScale"),alpha=read("pieceAlpha")})
    if not enabled or not placed or placed.shown==false then return nil end
    return placed,MF.Layout(units(width,height),read("minimapSize"),shows(),textScale())
end
local function syncTimers()
    local active=st.L and ui.root:IsVisible()
    local function ticker(key,needed,delay,fn)
        if needed and not st[key] then
            st[key]=addon.Performance.Timer("MinimapFrame.NewTicker."..key,C_Timer.NewTicker,delay,safe(fn,"minimap_"..key))
        elseif not needed and st[key] then st[key]:Cancel(); st[key]=nil end
    end
    ticker("clock",active and (st.L.clock.shown or on("minimapCalendar") or on("minimapCompartment")),1,periodic)
    ticker("coords",active and st.moving and on("minimapCoords"),.2,refreshCoords)
    if active and st.theme.glass and not read("reduceMotion") and ui.over.sweep.CreateAnimationGroup then
        if not st.rotation then
            st.rotation=ui.over.sweep:CreateAnimationGroup()
            local turn=st.rotation:CreateAnimation("Rotation")
            turn:SetDegrees(-360); turn:SetDuration(9)
            st.rotation:SetLooping("REPEAT")
        end
        if not st.rotation:IsPlaying() then st.rotation:Play() end
    elseif st.rotation then st.rotation:Stop() end
end
function UI.Apply()
    if not st.ready or not ui.root then return end
    if combat() then st.pending=true; return end
    st.pending=false
    local ok,fault=addon.DiagnosticAPI.Try(function()
        local width,height=viewport()
        local placed,L=plan(width,height)
        if not placed then
            release(); ui.root:Hide(); st.rect=nil; st.L=nil; syncTimers()
            if addon.NotificationsUI and addon.NotificationsUI.Invalidate then addon.NotificationsUI.Invalidate() end
            return
        end
        st.L,st.theme=L,theme()
        st.zoneText,st.coordsText,st.clockText=nil,nil,nil
        local k=placed.scale
        ui.root:SetScale(k)
        ui.root:ClearAllPoints(); ui.root:SetPoint("TOPLEFT",UIParent,"TOPLEFT",placed.left/k,-placed.top/k)
        ui.root:SetSize(L.width,L.height)
        ui.root:Show()
        draw(L,st.theme,placed.alpha or 1)
        applyNatives(true)
        st.rect={left=placed.left,top=placed.top,width=L.width*k,height=L.height*k,scale=k}
        local speed=G("GetUnitSpeed") and plain(GetUnitSpeed("player"))
        if speed then st.moving=speed>0 end
        refreshLive()
        syncTimers()
        if addon.NotificationsUI and addon.NotificationsUI.Invalidate then addon.NotificationsUI.Invalidate() end
    end)
    if not ok then addon.DiagnosticAPI.Record("interface","minimap_failed",fault,{stage="minimap_apply"}) end
end
function UI.Refresh() safe(refreshLive,"minimap_refresh")() end
-- Retângulo da peça (origem no alto à esquerda, unidades do UIParent): as notificações se ancoram abaixo dele.
function UI.Rect()
    if not ui.root or not ui.root:IsShown() or not st.rect then return nil end
    return {left=st.rect.left,top=st.rect.top,width=st.rect.width,height=st.rect.height}
end
-- 0.56.3: retângulo que a peça ocupa com as preferências de agora (mesmo formato de Rect), sem esperar o UI.Apply do
-- quadro seguinte. A área livre das janelas da conta usa este: trocar o Tamanho do texto redesenha a janela na mesma
-- hora, e o minimapa só se reposicionava depois, deixando a janela com o topo da área antiga. false: peça desligada ou
-- escondida; nil: o minimapa ainda não começou (vale o quadro medido).
function UI.PlannedRect(width,height)
    if not st.ready or not ui.root then return nil end
    local placed,L=plan(width,height)
    if not placed then return false end
    return {left=placed.left,top=placed.top,width=L.width*placed.scale,height=L.height*placed.scale}
end
-- O espaço de referência não depende do rastreador real, que pode limitar ou deslocar o minimapa.
function UI.ReferenceRect(width,height)
    if not st.ready or not ui.root then return nil end
    local value=addon.Pieces.Resolve("minimap",{}, {scale=read("interfaceScale"),alpha=read("pieceAlpha")})
    local base=MF.Bounds(width,height,units(width,height),addon.Settings.Describe("minimapSize").default,nil,textScale())
    return {left=base.left+base.width*(1-value.scale),top=base.top,width=base.width*value.scale,height=base.height*value.scale}
end
local function schedule()
    if st.queued then return end
    st.queued=true
    addon.Performance.Timer("MinimapFrame.After",C_Timer.After,0,safe(function() st.queued=false; UI.Apply() end,"minimap_schedule"))
end
UI.Schedule=schedule
local function enterZoom()
    local level=MF.EnterZoom(read("minimapZoomOnEnter"),select(2,zoomState()))
    local map=G("Minimap")
    if level and map and map.SetZoom then map:SetZoom(level) end
end
-- Medida do terreno (autoteste e testes): as condições em que o jogo desenha o terreno no disco (MinimapFrame.Terrain).
function UI.Terrain()
    local map=G("Minimap")
    if not map then return false,{"sem Minimap"},{} end
    local m={visible=plain(map:IsVisible()),alpha=map.GetEffectiveAlpha and plain(map:GetEffectiveAlpha()) or plain(map:GetAlpha()),
        strata=plain(map:GetFrameStrata()),level=plain(map:GetFrameLevel()),scale=effectiveScale(map),renderScale=st.renderScale}
    if st.native then m.nativeStrata,m.nativeLevel=st.native.strata,st.native.level end
    local api=G("C_Minimap")
    if api and api.GetDrawGroundTextures then local okDraw,draw=pcall(api.GetDrawGroundTextures); m.ground=okDraw and plain(draw) or nil end
    local hybrid=G("HybridMinimap")
    m.hybrid=hybrid and hybrid.IsVisible and plain(hybrid:IsVisible())==true or false
    m.canvas=m.hybrid and hybrid.MapCanvas and plain(hybrid.MapCanvas:IsVisible())==true or false
    local passed,why=MF.Terrain(m)
    return passed,why,m
end

-- options: { Settings, Pieces = função da camada de posições do perfil, Button = handle do botão do NerdWow }
function UI.Initialize(settings,options)
    options=options or {}
    st.settings,st.pieces=settings,options.Pieces
    minimapButton=options.Button
    if not rawget(_G,"CreateFrame") or not G("Minimap") or not G("MinimapCluster") then return end
    build()
    local events=CreateFrame("Frame")
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","ZONE_CHANGED","ZONE_CHANGED_INDOORS",
        "ZONE_CHANGED_NEW_AREA","UPDATE_PENDING_MAIL","CALENDAR_UPDATE_PENDING_INVITES","MINIMAP_UPDATE_ZOOM","DISPLAY_SIZE_CHANGED",
        "PLAYER_STARTED_MOVING","PLAYER_STOPPED_MOVING","UI_SCALE_CHANGED","ADDON_LOADED","CVAR_UPDATE"}) do pcall(events.RegisterEvent,events,event) end
    -- MINIMAP_PING não é registrado: na 12.1.7 ele é CallbackEvent com HasRestrictions e SecretPayloads
    -- (MinimapDocumentation); o RegisterEventCallback dele por addon dá ADDON_ACTION_FORBIDDEN (taint.log da 0.26.0,
    -- MinimapFrame.lua:712). O sinal fica só o nativo do Minimap.
    events:SetScript("OnEvent",addon.Performance.Wrap("MinimapFrame.OnEvent",function(_,event,...)
        local a=...
        if event=="CVAR_UPDATE" and a~="coordsByTenths" and a~="timeMgrUseMilitaryTime" and a~="timeMgrUseLocalTime" then return end
        safe(function()
            if event=="PLAYER_STARTED_MOVING" or event=="PLAYER_STOPPED_MOVING" then
                st.moving=event=="PLAYER_STARTED_MOVING"
                syncTimers()
                if on("minimapCoords") then refreshCoords() end
                return
            end
            if event=="PLAYER_ENTERING_WORLD" then st.ready=true; enterZoom(); UI.Apply(); return end
            if event=="PLAYER_REGEN_DISABLED" then st.combat=true; return end
            if event=="PLAYER_REGEN_ENABLED" then st.combat=false; if st.pending then UI.Apply() end; return end
            if event=="ZONE_CHANGED_NEW_AREA" then enterZoom() end
            if event=="ADDON_LOADED" then if a=="Blizzard_TimeManager" then schedule() end; return end
            if event=="DISPLAY_SIZE_CHANGED" or event=="UI_SCALE_CHANGED" then schedule(); return end
            refreshLive()
        end,"minimap_event")()
    end))
    ui.root:SetScript("OnHide",syncTimers)
    ui.root:SetScript("OnShow",syncTimers)
    ui.events=events
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key:match("^minimap") or key=="reduceMotion" or key=="theme" or key=="themeAuto" or key=="textSize" or key=="interfaceScale" or key=="pieceAlpha"
                or key=="pieces" or key=="profile" then schedule(); return end
        end
    end)
end

-- Inspeção e testes -----------------------------------------------------------------------------------------------
function UI.Surface()
    return {root=ui.root,head=ui.head,zone=ui.zone,tracking=ui.tracking,calendar=ui.calendar,disc=ui.disc,holder=ui.holder,renders=st.renders,
        shade=ui.over and ui.over.shade,over=ui.over,rim=ui.over and ui.over.rim,
        sweep=ui.over and ui.over.sweep,coords=ui.over and ui.over.coords,mail=ui.mail,zoomIn=ui.zoomIn,zoomOut=ui.zoomOut,
        compartment=ui.compartment,clock=ui.clock,
        layout=st.L,rect=UI.Rect(),theme=st.theme and st.theme.key,adopted=st.adopted,hidden=st.hidden,pending=st.pending}
end
-- Testes e autoteste: correio novo com remetentes fictícios (lista) ou sem correio (false); nil volta ao jogo.
function UI.SetMailForTest(value) st.mailTest=value; UI.Refresh() end
-- Coordenadas fixas ({x,y} de 0 a 1), false (instância: o jogo não informa) ou nil (volta ao jogo).
function UI.SetCoordsForTest(value) st.coordsTest=value; UI.Refresh() end
function UI.SetNearbyForTest(list) st.nearbyTest=list end
-- Só a captura usa um disco fictício. O teste do terreno real é executado antes desta troca.
function UI.SetShotFixture(enabled)
    if not ui.holder or (enabled==true)==(st.shotFixture==true) then return end
    if enabled then
        st.shotAlpha=ui.holder:GetAlpha()
        if not ui.disc.fixture then
            ui.disc.fixture=Kit.texture(ui.disc,"BACKGROUND",0,"disk")
            ui.disc.fixture:SetAllPoints(ui.disc)
            Kit.vertical(ui.disc.fixture,"37454c",1,"151c25",1)
        end
        st.shotFixture=true
        ui.disc.fixture:Show(); ui.holder:SetAlpha(0)
    elseif st.shotFixture then
        ui.holder:SetAlpha(st.shotAlpha)
        ui.disc.fixture:Hide(); st.shotAlpha=nil; st.shotFixture=nil
    end
    UI.Apply()
end
function UI.ZoomState() return zoomState() end
function UI.CoordsText() return coordsText() end
function UI.ClockText() return clockText() end
