local _,addon=...
local UI={}
addon.StatusBarsUI=UI
local S,Data,Kit=addon.StatusBars,addon.StatusBarData,addon.Window.Kit
local Native=addon.NativeStatusBars
local st,ui={},{}
local GAIN_TIME,FILL_TIME,NOTICE_TIME=1.7,1.1,3
local LABEL_BG="171221"
local XP_COLORS={normal={"ec8cf0","46003f"},rested={"7cc0ff","002a6e"},
    lilac={"b69bff","4f3596"},mint={"6ee4b4","167a80"}}
local REACTIONS={{"e64e57","6e172c"},{"e75857","721c29"},{"ff9a54","773b24"},{"ead662","785831"},
    {"72df7b","21523f"},{"5fdf9c","185344"},{"51e6aa","0d574a"},{"78edcd","126663"}}
local RENOWN={"73beff","204a92"}
local EVENTS={"PLAYER_ENTERING_WORLD","PLAYER_XP_UPDATE","UPDATE_EXHAUSTION","PLAYER_UPDATE_RESTING",
    "PLAYER_LEVEL_UP","PLAYER_MAX_LEVEL_UPDATE","UPDATE_EXPANSION_LEVEL","ENABLE_XP_GAIN","DISABLE_XP_GAIN",
    "UPDATE_FACTION","MAJOR_FACTION_RENOWN_LEVEL_CHANGED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED",
    "PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","EDIT_MODE_LAYOUTS_UPDATED","CVAR_UPDATE","PET_BATTLE_OPENING_START","PET_BATTLE_CLOSE"}

-- Só a geometria dos sistemas do HUD. Nunca percorra filhos ou regiões com valores secretos.
local HUD={"MainActionBar","MultiBarBottomLeft","MultiBarBottomRight","MultiBarRight","MultiBarLeft",
    "MultiBar5","MultiBar6","MultiBar7","StanceBar","PetActionBar","PossessActionBar","OverrideActionBar",
    "ExtraActionBarFrame","ZoneAbilityFrame","ChatFrame1","MicroMenuContainer","BagsBar",
    "MainStatusTrackingBarContainer","SecondaryStatusTrackingBarContainer","PlayerFrame","TargetFrame","FocusFrame",
    "PlayerCastingBarFrame","ObjectiveTrackerFrame"}
local names={StanceBar="Barra de postura",PetActionBar="Barra do ajudante",PossessActionBar="Barra de possessão",
    OverrideActionBar="Barra de ações temporária",ExtraActionBarFrame="Ação extra",ZoneAbilityFrame="Habilidade da área",
    ChatFrame1="Bate-papo",MicroMenuContainer="Microbotões",BagsBar="Bolsas",PlayerFrame="Quadro do jogador",
    TargetFrame="Quadro do alvo",FocusFrame="Quadro do foco",PlayerCastingBarFrame="Barra de lançamento",
    ObjectiveTrackerFrame="Rastreador de objetivos",MainStatusTrackingBarContainer="Barra de status principal",
    SecondaryStatusTrackingBarContainer="Barra de status secundária",NerdWowCornerLeft="Canto esquerdo",NerdWowCornerRight="Canto direito"}
local labels={ChatFrame1="CHAT_FRAME",MicroMenuContainer="MICRO_MENU",BagsBar="BAGS",PlayerFrame="PLAYER_FRAME",
    TargetFrame="TARGET_FRAME",FocusFrame="FOCUS_FRAME",ObjectiveTrackerFrame="OBJECTIVE_TRACKER"}
local numbers={MainActionBar=1,MultiBarBottomLeft=2,MultiBarBottomRight=3,MultiBarRight=4,MultiBarLeft=5,
    MultiBar5=6,MultiBar6=7,MultiBar7=8}
function UI.HudNames() return {unpack(HUD)} end

local function plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
local function systemName(name,frame)
    local number=numbers[name]
    local key=labels[name]
    local label=key and plain(rawget(_G,"HUD_EDIT_MODE_"..key.."_LABEL"))
    if number then
        local pattern=plain(rawget(_G,"HUD_EDIT_MODE_ACTION_BAR_LABEL"))
        if type(pattern)=="string" and pattern:find("%%[ds]") then return pattern:format(number) end
        return "Barra de ações "..number
    end
    if not label and frame then label=plain(frame.systemNameString) end
    if type(label)=="string" and label~="" and not label:find("%",1,true) then return label end
    return names[name] or name
end

local function obstacleRect(frame,height,base,name)
    if type(frame.GetRect)~="function" or type(frame.IsVisible)~="function" or plain(frame:IsVisible())~=true then return end
    local alpha=plain(frame.GetEffectiveAlpha) or plain(frame.GetAlpha)
    if type(alpha)=="function" then
        local a=plain(alpha(frame))
        if type(a)~="number" or a<=0 then return end
    end
    local l,b,w,h=frame:GetRect()
    l,b,w,h=plain(l),plain(b),plain(w),plain(h)
    local scale=type(frame.GetEffectiveScale)=="function" and plain(frame:GetEffectiveScale())
    if type(l)~="number" or type(b)~="number" or type(w)~="number" or type(h)~="number" or w<=0 or h<=0
        or type(scale)~="number" or scale<=0 then return end
    local k=scale/base
    return {name=systemName(name,frame),left=l*k,right=(l+w)*k,top=height-(b+h)*k,bottom=height-b*k}
end

function UI.Obstacles(xp,rep,includeCorners)
    local result={}
    local height,base=plain(UIParent:GetHeight()),plain(UIParent:GetEffectiveScale())
    if type(height)~="number" or type(base)~="number" or base<=0 then return result end
    local function measure(name)
        local frame=plain(rawget(_G,name))
        if not frame or (type(frame.IsForbidden)=="function" and plain(frame:IsForbidden())~=false) then return end
        if (name=="MainStatusTrackingBarContainer" or name=="SecondaryStatusTrackingBarContainer")
            and Native.WillReplace(frame,xp,rep) then return end
        local r=obstacleRect(frame,height,base,name)
        if r then result[#result+1]=r end
    end
    for _,name in ipairs(HUD) do measure(name) end
    if includeCorners then measure("NerdWowCornerLeft"); measure("NerdWowCornerRight") end
    return result
end

local function heightPixels(dock)
    return math.ceil(dock.extent*(addon.FontAPI.PixelsPerUnit(UIParent) or 1))
end
local function blockers(hits)
    local list,seen={},{}
    for _,r in ipairs(hits) do
        if not seen[r.name] then list[#list+1]=r.name; seen[r.name]=true end
    end
    return #list>0 and "Bloqueando: "..table.concat(list,", ") or ""
end
local function suspension(dock,hits)
    local pixels=heightPixels(dock)
    local message=blockers(hits)
    return {pixels=pixels,blockers=message,warning=string.format("A barra de status do NerdWow precisa de %d px livres no fundo da tela. %s. Abra o Modo de Edição (Esc > Modo de Edição) e suba as peças indicadas.",pixels,message)}
end

local function placementObstacles(xp,rep)
    local f=st.fixture
    if type(f)=="table" and f.conflict then
        local name=f.blocker or "MainActionBar"
        local w,h=UIParent:GetWidth(),UIParent:GetHeight()
        local left=name=="ChatFrame1" and .02 or name=="MicroMenuContainer" and .75 or .35
        return {{name=systemName(name),left=w*left,right=w*(left+.23),top=h*.8,bottom=h*.99}}
    end
    if type(f)=="table" and f.editing and not f.measure then return {} end
    return UI.Obstacles(xp,rep)
end

local function official(key,fallback)
    local value=rawget(_G,key)
    return type(value)=="string" and value~="" and value or fallback
end
local function format(key,fallback,...)
    local ok,value=pcall(string.format,official(key,fallback),...)
    if ok then return value end
    return string.format(fallback,...)
end
local function amount(value) return BreakUpLargeNumbers and BreakUpLargeNumbers(value) or tostring(value) end
local function now() return GetTime() end
local function read(key) return st.settings.Read(key) end
local function editing()
    local frame=rawget(_G,"EditModeManagerFrame")
    return frame and frame.IsEditModeActive and frame:IsEditModeActive()
end
local function percent(row) return row.capped and 1 or (row.max and row.value/row.max or 0) end
local function xpText(row)
    return format("XP_STATUS_BAR_TEXT","EXP: %d / %d",row.value,row.max)
end
function UI.AccountLabel() return official("REPUTATION_STATUS_BAR_LABEL_ACCOUNT_WIDE","(Bando de Guerra)") end
local function standing(row)
    if row.kind=="paragon" then return official("REPUTATION_PARAGON","Paragão") end
    if row.blue and row.rank then return format("RENOWN_LEVEL_LABEL","Renome %d",row.rank) end
    return row.standing or row.reaction and official("FACTION_STANDING_LABEL"..row.reaction,nil)
end
local function repText(row)
    local name=row.name
    if row.account then name=name.." "..UI.AccountLabel() end
    local label=standing(row)
    if label then name=name.." · "..label end
    if not row.capped and row.max then name=name.." · "..amount(row.value).." / "..amount(row.max) end
    if row.reward then name=name.." · Recompensa disponível" end
    return name
end
local function text(row,kind) return kind=="xp" and xpText(row) or repText(row) end
local function icon(tex,row)
    if row.atlas then tex:SetAtlas(row.atlas)
    elseif row.icon then tex:SetTexture(row.icon)
    else tex:Hide(); return false end
    tex:Show(); return true
end
local function speak(row,kind)
    if not st.fixture then
        addon.Window.SpeakFocus(read("statusNarrate"),text(row,kind)..(" · %d%%"):format(math.floor(percent(row)*100+.5)))
    end
end

local function tipLines(row,kind)
    local lines={text(row,kind)}
    if kind=="xp" then
        if row.restName and type(row.restMultiplier)=="number" then
            lines[#lines+1]=format("EXHAUST_TOOLTIP1","%s. Experiência: %d%%.",row.restName,row.restMultiplier*100)
        end
        if row.rest then lines[#lines+1]=("EXP descansada disponível: %s"):format(amount(row.rest)) end
    end
    if row.max and not row.capped and not row.reward then
        lines[#lines+1]=("Faltam %s para avançar."):format(amount(math.max(0,row.max-row.value)))
    end
    local total,rate=st.session.Rate(now(),row.id)
    lines[#lines+1]=("Nesta sessão: %s"):format(amount(total))
    if rate then lines[#lines+1]=("%s por hora"):format(amount(math.floor(rate+.5))) end
    if kind=="rep" then lines[#lines+1]="Clique para abrir Reputação." end
    return table.concat(lines,"\n")
end
local function showTip(bar)
    if not bar.data or not st.sizes then return end
    local tip=ui.tip
    local w=math.min(st.sizes.body*24,ui.root:GetWidth())
    local pad=st.sizes.body*.65
    tip:Show()
    local h=st.ts.text(tip.text,tipLines(bar.data,bar.kind),"body",w-2*pad,1.5)
    tip:SetSize(w,math.ceil(h)+2*pad)
    tip:ClearAllPoints(); tip:SetPoint("BOTTOM",bar,"TOP",0,6)
    Kit.anchor(tip.text,tip,pad,pad)
    Kit.ink(tip.text,"fff6ff",1)
    tip:Show()
end

local function line(parent,layer)
    return parent:CreateLine(nil,layer)
end
local function segment(object,parent,x1,y1,x2,y2,width,hex,alpha)
    object:SetStartPoint("TOPLEFT",parent,x1,-y1)
    object:SetEndPoint("TOPLEFT",parent,x2,-y2)
    object:SetThickness(width)
    local r,g,b=Kit.rgb(hex)
    object:SetColorTexture(r,g,b,alpha)
    object:Show()
end

local function createBar(kind)
    local b=CreateFrame(kind=="xp" and "Frame" or "Button",nil,ui.rail)
    b.kind=kind
    b:SetMouseMotionEnabled(true)
    if kind=="rep" then
        b:EnableMouse(true)
        b:SetScript("OnClick",function()
            if b.data and not st.fixture and not InCombatLockdown() then Data.OpenReputation(b.data.id) end
        end)
    end
    b.track=Kit.texture(b,"BACKGROUND")
    b.forecast=Kit.texture(b,"BORDER")
    b.progress=CreateFrame("StatusBar",kind=="xp" and "NerdWowExperienceProgress" or "NerdWowReputationProgress",b)
    b.progress:SetAllPoints()
    b.progress:SetStatusBarTexture(Kit.WHITE)
    b.effects=CreateFrame("Frame",nil,b); b.effects:SetAllPoints(); b.effects:SetFrameLevel(b.progress:GetFrameLevel()+1)
    b.gain=Kit.texture(b.effects,"ARTWORK"); b.highlight=Kit.texture(b.effects,"ARTWORK",1)
    Kit.vertical(b.gain,"fff1c4",1,"e6a25e",.55)
    b.highlight:SetAllPoints(b.effects)
    Kit.tint(b.highlight,"fff1c4",.52)
    b.tick=Kit.texture(b.effects,"ARTWORK",2)
    b.divisions={}
    for i=1,19 do b.divisions[i]=Kit.texture(b.effects,"BORDER") end
    b.stripes={}
    b.caption=CreateFrame("Frame",nil,b.effects); b.caption:SetFrameLevel(b.effects:GetFrameLevel()+1)
    b.caption.bg=Kit.texture(b.caption,"BACKGROUND"); b.caption.bg:SetAllPoints()
    b.text=Kit.label(b.caption); b.text:SetJustifyH("CENTER"); b.text.nerdContrastBg=LABEL_BG
    b.icon=Kit.texture(b.caption,"OVERLAY")
    b:SetScript("OnEnter",function()
        if not b.data then return end
        b.hover=true
        b.caption:Show(); showTip(b); speak(b.data,kind)
    end)
    b:SetScript("OnLeave",function()
        b.hover=false
        ui.tip:Hide()
        if kind=="xp" and not st.always then b.caption:Hide() end
    end)
    return b
end
local function build()
    ui.root=CreateFrame("Frame","NerdWowStatusBars",UIParent)
    ui.root:SetFrameStrata("MEDIUM")
    if ui.root.SetRolesets then ui.root:SetRolesets("statusBars") end
    ui.root:Hide()
    ui.rail=CreateFrame("Frame","NerdWowStatusBarRail",ui.root)
    ui.base=Kit.texture(ui.rail,"BACKGROUND")
    ui.edge={Kit.texture(ui.rail,"BORDER"),Kit.texture(ui.rail,"BORDER"),Kit.texture(ui.rail,"BORDER"),Kit.texture(ui.rail,"BORDER")}
    ui.seam=Kit.texture(ui.rail,"ARTWORK")
    ui.xp,ui.rep=createBar("xp"),createBar("rep")
    ui.tip=CreateFrame("Frame",nil,ui.root)
    ui.tip:SetFrameStrata("TOOLTIP"); ui.tip:Hide()
    ui.tip.bg=Kit.texture(ui.tip,"BACKGROUND"); ui.tip.bg:SetAllPoints()
    ui.tip.bg:SetColorTexture(.07,.05,.1,.98)
    ui.tip.text=Kit.label(ui.tip)
    ui.banner=CreateFrame("Frame",nil,ui.root)
    ui.banner:SetFrameStrata("HIGH"); ui.banner:Hide()
    ui.banner.bg=Kit.texture(ui.banner,"BACKGROUND"); ui.banner.bg:SetAllPoints()
    ui.banner.bg:SetColorTexture(.09,.07,.13,.96)
    ui.banner.text=Kit.label(ui.banner)
    ui.banner.text.nerdContrastBg=LABEL_BG
    ui.banner.icon=Kit.texture(ui.banner,"OVERLAY")
end

local function caption(b,row,width)
    local size=st.sizes.body
    local label=text(row,b.kind)
    b:Show(); b.caption:Show()
    local natural=st.ts.line(b.text,label,"body","fff6ff")
    local badge=icon(b.icon,row) and size*1.55 or 0
    local margin=size*.55
    local textW=math.min(natural,math.max(1,width-2*margin-badge))
    local height=st.ts.text(b.text,label,"body",textW,1.45)
    local h=math.max(math.ceil(height)+size*.4,badge)
    local w=textW+badge+margin*2
    Kit.ink(b.text,"fff6ff",1); Kit.tint(b.caption.bg,LABEL_BG,1)
    Kit.anchor(b.caption,b,(width-w)/2,0,w,h)
    Kit.anchor(b.text,b.caption,margin+badge,(h-height)/2)
    if badge>0 then Kit.anchor(b.icon,b.caption,margin,(h-size)/2,size,size) end
    return h
end

local function forecast(b,row,w,h,d)
    local f=row.forecast and row.forecast/row.max
    local edge=f and math.max(0,math.min(w,w*f))
    local start=row.value/row.max*w
    if edge and edge>start then
        Kit.anchor(b.forecast,b,start,0,edge-start,h)
        Kit.vertical(b.forecast,"6ee4b4",.5,"167a80",.36)
        b.forecast:Show()
    else b.forecast:Hide() end
    local count=0
    if b.forecast:IsShown() then
        local step=math.max(8,d.row*.42)
        local slant=h*.45
        for x=start-slant,edge,step do
            local x0,x1=math.max(start,x),math.min(edge,x+slant)
            if x1>x0 then
                count=count+1
                local stroke=b.stripes[count] or line(b.effects,"ARTWORK")
                b.stripes[count]=stroke
                segment(stroke,b.effects,x0,h*(1-(x0-x)/slant),x1,h*(1-(x1-x)/slant),1,"dafff4",.28)
            end
        end
    end
    for i=count+1,#b.stripes do b.stripes[i]:Hide() end
    if edge then
        local tick=math.max(2,d.seam*1.3)
        Kit.anchor(b.tick,b.effects,math.max(0,edge-tick),0,tick,h)
        Kit.tint(b.tick,"dafff4",1); b.tick:Show()
    else b.tick:Hide() end
end
local function setProgress(bar,fraction)
    bar.progress:SetValue(fraction*(bar.progressMax or 1))
end
local function drawBar(bar,row,w,h,d)
    bar.data=row
    Kit.vertical(bar.track,"140f22",1,"30213d",1); bar.track:SetAllPoints()
    local colors
    if bar.kind=="xp" then
        local glass=st.theme.key=="nerdistorias"
        colors=row.rested and (glass and XP_COLORS.mint or XP_COLORS.rested) or (glass and XP_COLORS.lilac or XP_COLORS.normal)
        forecast(bar,row,w,h,d)
    else colors=row.blue and RENOWN or REACTIONS[row.reaction] or {st.theme.metal,st.theme.cover2} end
    bar.progressMax=row.max or 1
    bar.progress:SetMinMaxValues(0,bar.progressMax)
    Kit.vertical(bar.progress:GetStatusBarTexture(),colors[1],1,colors[2],1)
    bar.progress:SetValue(row.capped and bar.progressMax or row.value)
    for i,t in ipairs(bar.divisions) do
        Kit.anchor(t,bar.effects,w*i/20,0,1,h)
        Kit.tint(t,"100820",.55)
    end
    bar.caption:ClearAllPoints(); bar.caption:SetPoint("CENTER",bar,"CENTER")
    bar.caption:SetShown(bar.kind=="rep" or st.always==true or bar.hover==true)
    bar:Show()
end

-- Uma única medição atende à faixa e à prévia. A prévia não reserva espaço nem recebe entrada.
local function hidePreview()
    if ui.preview then
        ui.preview:SetScript("OnUpdate",nil)
        ui.preview:Hide()
    end
end

local function outline(p,i,r)
    local border=p.outlines[i]
    if not border then
        border={}
        p.outlines[i]=border
        for j=1,4 do
            local line=Kit.texture(p,"BORDER",2)
            Kit.tint(line,"ff303d",1)
            border[j]=line
        end
    end
    if border.left==r.left and border.top==r.top and border.right==r.right and border.bottom==r.bottom then return end
    border.left,border.top,border.right,border.bottom=r.left,r.top,r.right,r.bottom
    local w,h=r.right-r.left,r.bottom-r.top
    local t=math.min(3,w/2,h/2)
    Kit.anchor(border[1],UIParent,r.left,r.top,w,t)
    Kit.anchor(border[2],UIParent,r.left,r.bottom-t,w,t)
    Kit.anchor(border[3],UIParent,r.left,r.top,t,h)
    Kit.anchor(border[4],UIParent,r.right-t,r.top,t,h)
    for _,line in ipairs(border) do line:Show() end
end

local function previewColor()
    local p=ui.preview
    local d=p.dock
    local placed,hits=S.Place(d,UIParent:GetHeight(),placementObstacles(st.showXP~=nil,st.showRep~=nil))
    for i,r in ipairs(hits) do outline(p,i,r) end
    for i=#hits+1,#p.outlines do
        local border=p.outlines[i]
        if border.left then
            border.left=nil
            for _,line in ipairs(border) do line:Hide() end
        end
    end
    local message=blockers(hits)
    if p.message==message then return end
    p.message=message
    Kit.tint(p.fill,placed and "26bb76" or "ec464e",.68)
    local value=("Espaço das barras do NerdWow: %d px"):format(heightPixels(d))
    if message~="" then value=value.."  ·  "..message end
    local w,pad=d.right-d.left,st.sizes.body*.7
    local width=st.ts.line(p.label,value,"body","fff6ff")
    local h=math.min(d.extent,p.label:GetHeight())
    if width>w-2*pad then
        width=w-2*pad
        h=st.ts.text(p.label,value,"body",width,1.4)
        Kit.ink(p.label,"fff6ff",1)
    end
    Kit.anchor(p.plate,p,(w-width)/2-pad,(d.extent-h)/2,width+2*pad,h)
    Kit.tint(p.plate,LABEL_BG,1)
    Kit.anchor(p.label,p,(w-width)/2,(d.extent-h)/2,width,h)
end

local function updatePreview(p,elapsed)
    p.elapsed=p.elapsed+elapsed
    if p.elapsed<.10 then return end
    p.elapsed=0
    local ok,fault=addon.DiagnosticAPI.Try(previewColor)
    if not ok then
        hidePreview()
        addon.DiagnosticAPI.Record("interface","status_bars_failed",fault,{stage="status_preview"})
    end
end

local function showPreview(d)
    local p=ui.preview
    if not p then
        p=CreateFrame("Frame","NerdWowStatusPreview",UIParent)
        ui.preview=p
        p:SetFrameStrata("TOOLTIP")
        p:EnableMouse(false)
        p.fill=Kit.texture(p,"BACKGROUND"); p.fill:SetAllPoints()
        p.edge=Kit.texture(p,"BORDER")
        p.plate=Kit.texture(p,"ARTWORK")
        p.label=Kit.label(p); p.label:SetJustifyV("MIDDLE")
        p.label.nerdContrastBg=LABEL_BG
    end
    p.dock,p.elapsed,p.message=d,0,nil
    p.outlines=p.outlines or {}
    local w=d.right-d.left
    Kit.anchor(p,UIParent,d.left,UIParent:GetHeight()-d.bottom-d.extent,w,d.extent)
    Kit.anchor(p.edge,p,0,0,w,d.seam)
    Kit.tint(p.edge,st.theme.metal,1)
    p:Show()
    previewColor()
    if not st.fixture or st.fixture.measure then p:SetScript("OnUpdate",updatePreview) end
end

local function layout(preview)
    local xp,rep=st.showXP,st.showRep
    local old=st.dock
    local d
    if xp or rep then
        ui.root:Show(); ui.rail:Show()
        local width,height=UIParent:GetWidth(),UIParent:GetHeight()
        local sizes=addon.FontAPI.Scale(read("textSize"))
        local scale=read("interfaceScale")/100
        -- O rótulo usa unidades de UIParent. A escala da interface afeta a moldura, sem diminuir a fonte.
        d=S.Dock(width,height,scale,sizes.body,xp,rep)
        st.sizes=sizes
        st.ts=Kit.Typesetter(function() return sizes end)
        st.theme=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),nil,addon.DialogueThemes.Fixed(st.settings.Get()))
        st.always=type(st.fixture)=="table" or read("statusXPText")==true
            or (C_CVar and C_CVar.GetCVarBool and C_CVar.GetCVarBool("xpBarText")==true)
        local w=d.right-d.left
        local inner=w-2*d.pad
        local xpH=xp and math.max(d.row,caption(ui.xp,xp,inner)+4) or 0
        local repH=rep and math.max(d.row,caption(ui.rep,rep,inner)+4) or 0
        d.extent=xpH+repH+2*d.pad+(xp and rep and d.seam or 0)
        if preview then
            ui.rail:Hide(); ui.root:Hide()
            st.dock,st.suspension=nil,nil
            if old and addon.CornersUI then addon.CornersUI.Schedule() end
            showPreview(d)
            return false
        end
        local placed,hits=S.Place(d,height,placementObstacles(type(st.fixture)=="table" or xp~=nil,type(st.fixture)=="table" or rep~=nil))
        if not placed then
            -- Sem área livre, as barras nativas ficam disponíveis até que a geometria mude.
            st.suspension=suspension(d,hits)
            ui.rail:Hide(); ui.root:Hide(); st.dock=nil
            if old and addon.CornersUI then addon.CornersUI.Schedule() end
            return false
        end
        local capture=st.fixture and st.fixture.dock and math.ceil(d.extent+4.1*math.min(width,height*3440/1440)/100) or d.extent
        if st.fixture and st.fixture.notice then capture=math.max(d.extent,height*.6-d.bottom) end
        capture=math.min(capture,height-d.bottom)
        Kit.anchor(ui.root,UIParent,d.left,height-d.bottom-capture,w,capture)
        Kit.anchor(ui.rail,ui.root,0,capture-d.extent,w,d.extent)
        Kit.anchor(ui.base,ui.rail,0,0,w,d.extent)
        Kit.vertical(ui.base,st.theme.cover1,1,st.theme.cover2,1)
        local edge=d.seam
        for i,t in ipairs(ui.edge) do
            if i<=2 then Kit.anchor(t,ui.rail,0,(i-1)*(d.extent-edge),w,edge)
            else Kit.anchor(t,ui.rail,(i-3)*(w-edge),0,edge,d.extent) end
            Kit.tint(t,st.theme.metal,.86)
        end
        ui.seam:SetShown(xp~=nil and rep~=nil)
        if xp and rep then
            Kit.anchor(ui.seam,ui.rail,d.pad,d.pad+xpH,inner,d.seam)
            Kit.horizontal(ui.seam,st.theme.metal,.55,st.theme.metalHi or st.theme.metal,.9)
        end
        local y=d.pad
        for _,entry in ipairs({{ui.xp,xp,xpH},{ui.rep,rep,repH}}) do
            local bar,row,h=entry[1],entry[2],entry[3]
            if row then
                Kit.anchor(bar,ui.rail,d.pad,y,inner,h); drawBar(bar,row,inner,h,d)
                y=y+h+d.seam
            else bar.hover=false; bar:Hide() end
        end
        ui.rail:Show()
    else
        ui.rail:Hide()
        if st.fixture and st.fixture.dock then
            local w,h=UIParent:GetWidth(),UIParent:GetHeight()
            local u=math.min(w,h*3440/1440)/100
            Kit.anchor(ui.root,UIParent,1.4*u,h-7*u,w-2.8*u,7*u)
        end
    end
    st.suspension=nil
    st.dock=d
    ui.root:SetShown(d~=nil or (st.fixture and st.fixture.dock==true) or (st.fixture==nil and st.notice~=nil))
    if (old and old.top)~=(d and d.top) and addon.CornersUI then addon.CornersUI.Schedule() end
    return true
end

-- Se o HUD mudar depois do leiaute, recolhe apenas a faixa própria. A restauração nativa é adiada em combate.
local function ensureClearance()
    local d=st.dock
    if not d then return true end
    local obstacles=UI.Obstacles(st.showXP~=nil,st.showRep~=nil,InCombatLockdown())
    local hits=S.Intersections(d,obstacles)
    if #hits==0 then ui.rail:Show(); return true end
    st.suspension=suspension(d,hits)
    ui.rail:Hide(); ui.root:Hide(); st.dock=nil
    if not InCombatLockdown() and addon.CornersUI then addon.CornersUI.Schedule() end
    return false
end

local function drawNotice(notice)
    local b=ui.banner
    if not notice then b:Hide(); return end
    b:Show()
    local sizes=st.sizes or addon.FontAPI.Scale(read("textSize"))
    local ts=st.ts or Kit.Typesetter(function() return sizes end)
    local cap=UIParent:GetWidth()*.8
    local w=math.min(cap,ts.line(b.text,notice.label,"winTitle","fff6ff")+sizes.body*2.8)
    local badge=icon(b.icon,notice) and sizes.body*1.75 or 0
    local h=ts.text(b.text,notice.label,"winTitle",w-badge-sizes.body*1.4,1.45)
    Kit.ink(b.text,"fff6ff",1)
    b:SetSize(w,h+sizes.body*1.2)
    b:ClearAllPoints(); b:SetPoint("CENTER",UIParent,"CENTER",0,0)
    Kit.anchor(b.text,b,sizes.body*.7+badge,sizes.body*.6)
    if badge>0 then Kit.anchor(b.icon,b,sizes.body*.7,sizes.body*.6,sizes.body*1.4,sizes.body*1.4) end
    b:Show()
end
local function paintGain(from,to,elapsed,flash)
    local bar=ui.xp
    if not bar:IsShown() then return end
    local t=math.min(1,elapsed/FILL_TIME)
    setProgress(bar,from+(to-from)*(1-(1-t)^3))
    local remaining=math.max(0,1-elapsed/GAIN_TIME)
    bar.gain:SetShown(remaining>0 and to>from)
    if bar.gain:IsShown() then
        local w,h=bar:GetWidth(),bar:GetHeight()
        if bar.from~=from or bar.to~=to or bar.gainWidth~=w or bar.gainHeight~=h then
            Kit.anchor(bar.gain,bar.effects,w*from,0,w*(to-from),h)
            bar.from,bar.to,bar.gainWidth,bar.gainHeight=from,to,w,h
        end
        bar.gain:SetAlpha(remaining)
    end
    bar.highlight:SetShown(flash==true and remaining>0)
    if bar.highlight:IsShown() then bar.highlight:SetAlpha(remaining) end
end
local function animate()
    local gain,notice=st.gain,st.notice
    local t=now()
    if gain then
        paintGain(gain.from,gain.to,t-gain.at,gain.flash)
        if t-gain.at>=GAIN_TIME then st.gain=nil end
    end
    if notice and t-notice.at>=NOTICE_TIME then
        st.notice=nil; drawNotice(nil)
        if not st.dock then ui.root:Hide() end
    end
    if not st.gain and not st.notice then ui.root:SetScript("OnUpdate",nil) end
end

local function render()
    hidePreview()
    if not st.ready or InCombatLockdown() then return end
    local pet=C_PetBattles and C_PetBattles.IsInBattle and C_PetBattles.IsInBattle()
    local xp,rep
    local sample=st.fixture
    local preview=sample and sample.editing or (sample==nil and editing() and not pet)
    if sample then xp,rep=sample.xp,sample.rep
    elseif sample==nil and not pet then
        xp=read("statusXP") and st.xp or nil
        rep=read("statusRep") and st.rep or nil
    end
    if not ui.root then
        if not (xp or rep or sample or st.notice) then return end
        build()
    end
    local previous=st.displayedWarning
    st.showXP,st.showRep=xp,rep
    local placed=layout(preview)
    local ok,fault=pcall(Native.Sync,placed and (type(sample)=="table" or xp~=nil) or false,placed and (type(sample)=="table" or rep~=nil) or false)
    if not ok then
        ui.root:Hide(); st.dock=nil
        if addon.CornersUI then addon.CornersUI.Schedule() end
        error(fault,0)
    end
    if placed and not ensureClearance() then
        Native.Sync(false,false); ui.root:Hide(); st.dock=nil
        if addon.CornersUI then addon.CornersUI.Schedule() end
    end
    if st.suspension and sample==nil and not st.warned then
        st.warned=true; addon.Wow.Print(st.suspension.warning)
    end
    st.displayedWarning=st.suspension and st.suspension.warning
    if previous~=st.displayedWarning and addon.ConfigurationUI and addon.ConfigurationUI.Refresh then addon.ConfigurationUI.Refresh() end
    ui.tip:Hide(); ui.xp.gain:Hide(); ui.xp.highlight:Hide()
    ui.root:SetScript("OnUpdate",nil)
    if preview then return end
    if sample then
        ui.root:SetScript("OnUpdate",nil)
        drawNotice(sample.notice)
        if sample.gain then paintGain(sample.gain.from,sample.gain.to,sample.gain.elapsed,sample.gain.flash) end
    elseif sample==nil then
        drawNotice(st.notice)
        if st.gain or st.notice then ui.root:SetScript("OnUpdate",animate); animate() end
    else drawNotice(nil) end
end

local function refresh(level,xpChanged,repChanged)
    if not st.ready then return end
    local xp,rep,gain,old,previousRep=st.xp,st.rep
    if xpChanged then xp=Data.XP(); gain,old=st.session.XP(xp,level) end
    if repChanged then rep=Data.Reputation(); previousRep=st.session.Reputation(rep) end
    if st.fixture==nil then
        local candidate=level or (xp and old and xp.level>old.level and xp.level)
        local levelUp=read("statusXP") and type(candidate)=="number" and candidate or nil
        if read("statusXP") and read("reduceMotion")~=true and xp and (levelUp or (gain and gain>0)) then
            st.gain={from=levelUp and 0 or percent(old),to=percent(xp),at=now(),flash=levelUp~=nil}
        end
        if levelUp then
            st.notice={label=("%s %d"):format(official("LEVEL","Nível"),levelUp),at=now()}
        elseif read("statusRep") and rep and previousRep and rep.kind==previousRep.kind and rep.rank and previousRep.rank and rep.rank>previousRep.rank then
            st.notice={label=rep.name.." · "..(standing(rep) or official("REPUTATION","Reputação")),icon=rep.icon,atlas=rep.atlas,at=now()}
        end
    end
    st.xp,st.rep=xp,rep
    -- Em combate, a geometria e a supressão estão congeladas. Só atualiza os valores dos controles próprios existentes.
    if InCombatLockdown() and st.dock and st.fixture==nil then
        if not ensureClearance() then Native.Sync(false,false); return end
        for _,entry in ipairs({{ui.xp,xp},{ui.rep,rep}}) do
            local bar,row=entry[1],entry[2]
            if bar:IsShown() and row then
                caption(bar,row,bar:GetWidth())
                drawBar(bar,row,bar:GetWidth(),bar:GetHeight(),st.dock)
            end
        end
        return
    end
    render()
end
local function safe(callback,...)
    local ok,fault=addon.DiagnosticAPI.Try(callback,...)
    if ok then return end
    if type(fault)=="table" and fault.message=="font_pending" then
        addon.FontAPI.Watch(function()
            addon.FontAPI.Watch(nil,"status_bars")
            safe(render)
        end,"status_bars")
    else addon.DiagnosticAPI.Record("interface","status_bars_failed",fault,{stage="status_bars"}) end
end
local function schedulePlacement()
    if not st.ready or st.placementQueued or (not st.dock and not read("statusXP") and not read("statusRep")) then return end
    st.placementQueued=true
    C_Timer.After(0,function()
        st.placementQueued=false
        if InCombatLockdown() then
            safe(function() if not ensureClearance() then Native.Sync(false,false) end end)
        else safe(render) end
    end)
end
function UI.Initialize(settings)
    local parent=rawget(_G,"UIParent")
    if not parent or not parent.CreateLine or not rawget(_G,"CreateFrame") or not rawget(_G,"C_Timer") or not rawget(_G,"GetTime") then return end
    local frame=CreateFrame("Frame")
    if not frame.RegisterEvent then return end
    st.settings,st.session=settings,S.Session(now())
    for _,event in ipairs(EVENTS) do frame:RegisterEvent(event) end
    frame:SetScript("OnEvent",function(_,event,value)
        value=plain(value)
        if event=="PLAYER_XP_UPDATE" and value~="player" then return end
        if event=="CVAR_UPDATE" and value~="xpBarText" then return end
        if event=="PLAYER_ENTERING_WORLD" then st.ready=true; st.xpChanged,st.repChanged=true,true
        elseif event=="UPDATE_FACTION" or event=="MAJOR_FACTION_RENOWN_LEVEL_CHANGED" then st.repChanged=true
        elseif event~="CVAR_UPDATE" and event~="DISPLAY_SIZE_CHANGED" and event~="UI_SCALE_CHANGED" then st.xpChanged=true end
        if event=="PLAYER_LEVEL_UP" and type(value)=="number" and not (issecretvalue and issecretvalue(value)) then st.level=value end
        if st.queued then return end
        st.queued=true
        C_Timer.After(0,function()
            local level,xpChanged,repChanged=st.level,st.xpChanged,st.repChanged
            st.queued,st.level=nil,nil
            st.xpChanged,st.repChanged=nil,nil
            safe(refresh,level,xpChanged,repChanged)
        end)
    end)
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter",schedulePlacement,UI)
        EventRegistry:RegisterCallback("EditMode.Exit",function()
            hidePreview()
            schedulePlacement()
        end,UI)
        EventRegistry:RegisterCallback("EditModeManager.UpdateBottomActionBarPositions",schedulePlacement,UI)
    end
    -- Pós-ganchos seguros: observam apenas as mudanças nativas. O callback mexe exclusivamente na faixa própria.
    if type(hooksecurefunc)=="function" then
        for _,name in ipairs(HUD) do
            local native=rawget(_G,name)
            if native and not (type(native.IsForbidden)=="function" and plain(native:IsForbidden())~=false) then
                for _,method in ipairs({"Show","Hide","SetShown"}) do
                    if type(native[method])=="function" then hooksecurefunc(native,method,schedulePlacement) end
                end
            end
        end
    end
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key:match("^status") or key=="theme" or key=="themeAuto" or key=="textSize" or key=="interfaceScale" or key=="profile" or key=="reduceMotion" then
                if read("reduceMotion") then st.gain=nil end
                safe(render)
                return
            end
        end
    end)
end

-- Referência do contêiner que pousa no conjunto (cantos hoje, bloco central depois).
function UI.Dock() return st.dock end
function UI.Suspension() return st.suspension end
function UI.ReferenceCorners() return type(st.fixture)=="table" and st.fixture.dock==true end
function UI.Available() return st.ready and type(UIParent.CreateLine)=="function" end
function UI.Surface() return {root=ui.root,rail=ui.rail,xp=ui.xp,rep=ui.rep,banner=ui.banner,dock=st.dock,preview=ui.preview} end
function UI.UseFixture(sample)
    if not st.ready then return end
    st.fixture=sample
    safe(render)
end
