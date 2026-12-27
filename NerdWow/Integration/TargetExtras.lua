local _,addon=...
local A,K={},addon.Window.Kit
addon.TargetExtras=A

local target,secondary="target","targettarget"
local casting={
    UNIT_SPELLCAST_START=true,UNIT_SPELLCAST_DELAYED=true,UNIT_SPELLCAST_STOP=true,
    UNIT_SPELLCAST_FAILED=true,UNIT_SPELLCAST_INTERRUPTED=true,UNIT_SPELLCAST_SUCCEEDED=true,
    UNIT_SPELLCAST_CHANNEL_START=true,UNIT_SPELLCAST_CHANNEL_UPDATE=true,UNIT_SPELLCAST_CHANNEL_STOP=true,
    UNIT_SPELLCAST_INTERRUPTIBLE=true,UNIT_SPELLCAST_NOT_INTERRUPTIBLE=true,
    UNIT_SPELLCAST_EMPOWER_START=true,UNIT_SPELLCAST_EMPOWER_UPDATE=true,UNIT_SPELLCAST_EMPOWER_STOP=true,
}
local other={"UNIT_HEALTH","UNIT_MAXHEALTH","UNIT_NAME_UPDATE","UNIT_PORTRAIT_UPDATE","UNIT_MODEL_CHANGED","UNIT_FLAGS"}
local states={
    cast={"Conjurando","cast",.68,.74,1},channel={"Canalizando","channel",.55,.92,.85},
    shield={"Não interrompível","shield",1,.85,.67},unknown={"Conjurando","?",.68,.74,1},
    interrupted={"Interrompida","×",1,.58,.49},done={"Concluída","done",.66,.96,.76},
}
local function secret(value) return issecretvalue and issecretvalue(value) end
local function public(value) if not secret(value) then return value end end
local function alpha(object,value,on,off)
    if secret(value) then return pcall(object.SetAlphaFromBoolean,object,value,on,off) end
    object:SetAlpha(value==true and on or off)
    return true
end
local function text(label,value,fallback)
    if not secret(value) and value==nil then value=fallback end
    if not pcall(label.SetText,label,value) then label:SetText(fallback) end
end
local function icon(texture,value)
    if not secret(value) and value==nil then value=134400 end
    if not pcall(texture.SetTexture,texture,value) then texture:SetTexture(134400) end
end
local function plate(root)
    local p={frame=CreateFrame("Frame",nil,root)}
    p.frame:EnableMouse(false)
    p.bg=K.roundRect(p.frame,"BACKGROUND",0)
    p.edge=K.ringRect(p.frame,"BORDER",0,"ring9_1")
    p.icon=K.texture(p.frame,"ARTWORK",0)
    p.name,p.note=K.label(p.frame),K.label(p.frame)
    p.track=K.texture(p.frame,"BACKGROUND",1)
    p.bar=CreateFrame("StatusBar",nil,p.frame)
    p.bar:EnableMouse(false)
    p.bar:SetStatusBarTexture(K.WHITE)
    p.bar:SetMinMaxValues(0,1)
    p.frame:Hide()
    return p
end
local shapes={
    cast={{1,5,9,5},{6,2,9,5},{6,8,9,5}},
    channel={{1,5,9,5},{4,2,1,5},{4,8,1,5}},
    done={{1,5,4,8},{4,8,9,2}},
    shield={{1,2,5,1},{5,1,9,2},{9,2,8,6},{8,6,5,9},{5,9,2,6},{2,6,1,2}},
}
local function signal(root)
    local p={frame=CreateFrame("Frame",nil,root)}
    p.frame:EnableMouse(false)
    p.bg=K.roundRect(p.frame,"BACKGROUND",0)
    p.edge=K.ringRect(p.frame,"BORDER",0,"ring6_2")
    p.text=K.label(p.frame)
    p.text:SetJustifyV("MIDDLE")
    p.frame:Hide()
    return p
end

local colors={"89dbb2","f5d870","ffad6a","ff7777"}
local heights={5,8,11,14}
local function indicators(root)
    local threat,quest=signal(root),signal(root)
    threat.text:SetJustifyH("RIGHT")
    threat.ticks={}
    for i=1,4 do threat.ticks[i]=K.texture(threat.frame,"ARTWORK",0) end
    quest.sign=K.label(quest.frame)
    quest.sign:SetJustifyV("MIDDLE")
    return threat,quest
end

local function placeSignals(c,v,px,lift)
    local t,q=v.threat,v.quest
    local ts=v.ts
    local probe=c.view.probe
    local digits=ts.line(probe,"100%","number")
    local title,h=ts.line(probe,"Chefe de missão","number")
    local sign=ts.line(probe,"!","heading")
    probe:Hide()
    ts.font(t.text,"number","ffebc2",1)
    t.text:SetWordWrap(false)
    ts.font(q.text,"number","ffebc2",1)
    ts.font(q.sign,"heading","ffcf68",1)
    q.text:SetText("Chefe de missão")
    q.sign:SetText("!")
    q.text:SetWordWrap(false)
    q.sign:SetWordWrap(false)
    local height=math.max(26*px,h+8*px)
    local tw=math.max(78*px,digits+40*px)
    local qw=math.max(128*px,title+sign+22*px)
    local gap=6*px
    for i,p in ipairs({t,q}) do
        local w=i==1 and tw or qw
        local f=p.frame
        f:ClearAllPoints()
        f:SetPoint("BOTTOMLEFT",c.root,"TOPLEFT",i==1 and 0 or tw+gap,lift)
        f:SetSize(w,height)
        f:SetFrameLevel(c.root:GetFrameLevel()+4)
        p.bg.Place(0,0,w,height,6*px)
        p.bg.Color("302332",1,"18131e",1)
        p.edge.Place(0,0,w,height,6*px,px)
        p.edge.Color("92714c",1)
    end
    K.anchor(t.text,t.frame,32*px,0,tw-40*px,height)
    K.anchor(q.sign,q.frame,8*px,0,sign,height)
    K.anchor(q.text,q.frame,sign+14*px,0,qw-sign-20*px,height)
    for i,tick in ipairs(t.ticks) do
        local h=heights[i]*px
        K.anchor(tick,t.frame,(8+6*(i-1))*px,(height+14*px)/2-h,4*px,h)
    end
    return tw+gap+qw,height
end

local function showThreat(p,status,percent)
    if status==nil and percent==nil then p.frame:Hide(); return end
    local available=type(status)=="number" and colors[status+1] and type(percent)=="number"
    p.text:SetText(available and string.format("%.0f%%",percent) or "—")
    for i,tick in ipairs(p.ticks) do
        K.tint(tick,available and i<=status+1 and colors[status+1] or "685967",1)
    end
    p.frame:Show()
end

local function reviseSignals(v)
    if public(UnitExists(target))~=true then
        v.threat.frame:Hide(); v.quest.frame:Hide()
        return
    end
    local ok,_,status,percent=pcall(UnitDetailedThreatSituation,"player",target)
    if not ok or secret(status) or secret(percent) then
        showThreat(v.threat,false,false)
    else
        showThreat(v.threat,status,percent)
    end
    local read,quest=pcall(UnitIsQuestBoss,target)
    v.quest.frame:SetShown(read and public(quest)==true)
end

local function build(root)
    local v={cast=plate(root),tot=plate(root)}
    v.threat,v.quest=indicators(root)
    local p=v.cast
    p.sign,p.shieldNote=K.label(p.frame),K.label(p.frame)
    p.shieldSign=CreateFrame("Frame",nil,p.frame)
    p.symbol=CreateFrame("Frame",nil,p.frame)
    p.strokes={}
    for key,segments in pairs(shapes) do
        local parent=key=="shield" and p.shieldSign or p.symbol
        local marks={}
        for i=1,#segments do
            marks[i]=K.texture(parent,"ARTWORK",1)
            K.tint(marks[i],"fbe4bd",1)
        end
        p.strokes[key]=marks
    end
    p.stripes=CreateFrame("Frame",nil,p.frame)
    p.hatch={}
    for i=1,18 do
        local mark=K.texture(p.stripes,"ARTWORK",1)
        mark:SetRotation(-math.pi/6)
        K.tint(mark,"ffd9aa",.53)
        p.hatch[i]=mark
    end
    local q=v.tot
    q.you=K.label(q.frame)
    q.emblem=K.texture(q.frame,"ARTWORK",-1,"disk")
    K.tint(q.emblem,"a78ab8",1)
    if q.frame.CreateMaskTexture then
        local mask=q.frame:CreateMaskTexture()
        mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(q.icon)
        q.icon:AddMaskTexture(mask)
    end
    return v
end
local function label(ts,object,role,color,parent,x,y,w,h)
    ts.font(object,role,color,1)
    object:SetWordWrap(false)
    object:SetNonSpaceWrap(false)
    K.anchor(object,parent,x,y,w,h)
end
local function layout(c,v)
    local w=UIParent:GetWidth()
    local scale=addon.FontAPI.PixelsPerUnit and addon.FontAPI.PixelsPerUnit(UIParent)
    local px=1/(scale or 1)
    local unit=w/100
    local g=c.geometry
    local ts=v.ts
    local title=g.q
    local width,height=math.min(w-g.left,math.max(224*px,10.7*unit)),math.max(50*px,1.9*unit,3.5*title)
    local gap=6*px
    local lift=math.max(68*px,5.6*unit,(g.reach and g.reach.top or 0)+gap)
    local signalWidth,signalHeight=placeSignals(c,v,px,lift)
    lift=lift+signalHeight+8*px
    local iconSide=math.min(height-8*px,math.max(30*px,1.18*unit))
    local pad=7*px
    for index,p in ipairs({v.tot,v.cast}) do
        p.frame:ClearAllPoints()
        p.frame:SetPoint("BOTTOMLEFT",c.root,"TOPLEFT",0,lift+(index-1)*(height+gap))
        p.frame:SetSize(width,height)
        p.frame:SetFrameLevel(c.root:GetFrameLevel()+3)
        p.bg.Place(0,0,width,height,9*px)
        p.bg.Color("30243e",1,"171320",1)
        p.edge.Place(0,0,width,height,9*px,px)
        p.edge.Color("a99ad0",1)
        K.anchor(p.icon,p.frame,pad,(height-iconSide)/2,iconSide,iconSide)
        local x=2*pad+iconSide
        local room=width-x-pad-(p.sign and 20*px or 0)
        label(ts,p.name,"body","fff5ff",p.frame,x,2*px,room,height*.38)
        label(ts,p.note,"note","e4d9fa",p.frame,x,height*.58,room,height*.38)
        K.anchor(p.track,p.frame,x,height*.44,room,math.max(5*px,.24*unit))
        K.tint(p.track,"0a0810",1)
        p.bar:SetAllPoints(p.track)
        if p.sign then
            label(ts,p.sign,"body","fbe4bd",p.frame,width-20*px,height*.28,17*px,height*.55)
            for _,frame in ipairs({p.symbol,p.shieldSign}) do
                K.anchor(frame,p.frame,width-20*px,(height-16*px)/2,16*px,16*px)
            end
            for key,segments in pairs(shapes) do
                local parent=key=="shield" and p.shieldSign or p.symbol
                local scale=1.6*px
                for i,line in ipairs(segments) do
                    local x1,y1,x2,y2=unpack(line)
                    local dx,dy=x2-x1,y2-y1
                    local mark=p.strokes[key][i]
                    mark:ClearAllPoints()
                    mark:SetPoint("CENTER",parent,"TOPLEFT",(x1+x2)*scale/2,-(y1+y2)*scale/2)
                    mark:SetSize(math.sqrt(dx*dx+dy*dy)*scale,1.5*px)
                    mark:SetRotation(math.atan2(-dy,dx))
                end
            end
            label(ts,p.shieldNote,"note","e4d9fa",p.frame,x,height*.58,room,height*.38)
            p.stripes:SetAllPoints(p.track)
            p.stripes:SetFrameLevel(p.bar:GetFrameLevel()+1)
            for i,mark in ipairs(p.hatch) do
                K.anchor(mark,p.stripes,(i-.7)*room/18,px,2*px,math.max(3*px,.17*unit))
            end
        else
            p.emblem:SetAllPoints(p.icon)
            label(ts,p.you,"note","e4d9fa",p.frame,x,height*.58,room,height*.38)
        end
    end
    v.bounds={left=g.left,top=g.top-lift-2*height-gap,width=math.max(width,signalWidth),height=2*height+gap+8*px+signalHeight}
end

local function castStyle(p,state,shield)
    local spec=states[state]
    p.note:SetText(spec[1]); p.sign:SetText(shapes[spec[2]] and "" or spec[2])
    p.shieldNote:SetText(states.shield[1])
    for key,marks in pairs(p.strokes) do
        for _,mark in ipairs(marks) do mark:SetShown(key=="shield" or key==spec[2]) end
    end
    p.bar:SetStatusBarColor(spec[3],spec[4],spec[5])
    if state=="done" then K.tint(p.track,"a8f6c1",1)
    elseif state=="interrupted" then K.tint(p.track,"67383b",1)
    else K.tint(p.track,"0a0810",1) end
    if not secret(shield) and shield==nil then shield=false end
    if not alpha(p.shieldSign,shield,1,0) then shield=false; p.sign:SetText("?") end
    alpha(p.symbol,shield,0,1); alpha(p.sign,shield,0,1); alpha(p.shieldNote,shield,1,0); alpha(p.note,shield,0,1)
    alpha(p.stripes,shield,1,0)
end
local function clearCast(v)
    v.id,v.channel,v.ended=nil,nil,nil
    if v.expire then v.expire:Cancel(); v.expire=nil end
    v.cast.frame:Hide()
end
local function reviseCast(v,event,_,_,_,detail,lastId)
    local p=v.cast
    if event=="UNIT_SPELLCAST_SUCCEEDED" and v.channel then return end
    local stop=event=="UNIT_SPELLCAST_STOP" or event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_CHANNEL_STOP"
        or event=="UNIT_SPELLCAST_EMPOWER_STOP" or event=="UNIT_SPELLCAST_INTERRUPTED"
    local id=public(lastId)
    if event=="UNIT_SPELLCAST_STOP" or event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_SUCCEEDED" then id=public(detail) end
    if v.expire and stop then return end
    local previous=v.id or v.ended
    local result
    if id~=nil and id==previous then
        if event=="UNIT_SPELLCAST_INTERRUPTED" or event=="UNIT_SPELLCAST_CHANNEL_STOP" and public(detail)~=nil then
            result="interrupted"
        elseif event=="UNIT_SPELLCAST_SUCCEEDED" then result="done" end
    end
    if result then
        v.id,v.ended=nil,nil
        if v.expire then v.expire:Cancel() end
        castStyle(p,result,false)
        p.bar:Hide()
        p.frame:Show()
        v.expire=C_Timer.NewTimer(.55,function() v.expire=nil; clearCast(v) end)
        return
    end
    if stop and (id==nil or id==v.id) then
        local ended=event=="UNIT_SPELLCAST_STOP" and id or nil
        clearCast(v)
        v.ended=ended
        return
    end
    local ok,name,_,texture,_,_,_,_,shield,_,castId=pcall(UnitCastingInfo,target)
    local channel=false
    if not ok or (not secret(name) and name==nil) then
        ok,name,_,texture,_,_,_,shield,_,_,_,castId=pcall(UnitChannelInfo,target)
        channel=true
    end
    if not ok or (not secret(name) and name==nil) then
        if not v.expire then clearCast(v) end
        return
    end
    if v.expire then v.expire:Cancel(); v.expire=nil end
    v.id,v.channel,v.ended=public(castId),channel,nil
    text(p.name,name,"Magia"); icon(p.icon,texture)
    local state=(not secret(shield) and shield==nil) and "unknown" or channel and "channel" or "cast"
    castStyle(p,state,shield)
    if event=="UNIT_SPELLCAST_INTERRUPTIBLE" or event=="UNIT_SPELLCAST_NOT_INTERRUPTIBLE" then
        p.frame:Show()
        return
    end
    local getter=channel and UnitChannelDuration or UnitCastingDuration
    local read,duration=pcall(getter,target)
    local enum=Enum and Enum.StatusBarTimerDirection
    local accepted=false
    if read and (secret(duration) or duration~=nil) and enum and Enum.StatusBarInterpolation then
        accepted=pcall(p.bar.SetTimerDuration,p.bar,duration,Enum.StatusBarInterpolation.Immediate,
            channel and enum.RemainingTime or enum.ElapsedTime)
        if not accepted and not v.reported then
            v.reported=true
            addon.DiagnosticAPI.Record("interface","target_cast_duration_refused",{message="Duração recusada pelo widget"},{stage="timer"})
        end
    end
    p.bar:SetShown(accepted)
    p.frame:Show()
end

local function reviseTot(v)
    local p=v.tot
    if public(UnitExists(secondary))~=true then p.frame:Hide(); return end
    local dead=public(UnitIsDead(secondary))==true
    p.note:SetText(dead and "Morto" or "Alvo do alvo")
    p.you:SetText("Você")
    local ok,same=pcall(UnitIsUnit,secondary,"player")
    if dead or not ok or not alpha(p.you,same,1,0) then same=false; p.you:SetAlpha(0) end
    alpha(p.note,same,0,1)
    local named,name=pcall(UnitName,secondary)
    if not named then name=nil end
    text(p.name,name,"Alvo do alvo")
    p.icon:SetTexture(nil)
    pcall(SetPortraitTexture,p.icon,secondary)
    p.icon:SetDesaturated(dead)
    p.bar:SetStatusBarColor(.44,.87,.77)
    local read,percent=pcall(UnitHealthPercent,secondary,false)
    p.bar:SetShown(read and pcall(p.bar.SetValue,p.bar,percent))
    p.frame:Show()
end

local function refresh(v,event,...)
    if event=="UNIT_ENTERED_VEHICLE" or public(UnitInVehicle("player"))==true then
        clearCast(v); v.tot.frame:Hide()
        v.threat.frame:Hide(); v.quest.frame:Hide()
        return
    end
    if event=="PLAYER_TARGET_CHANGED" then clearCast(v) end
    if not event or casting[event] or event=="PLAYER_TARGET_CHANGED" or event=="UNIT_EXITED_VEHICLE" or event=="PLAYER_ENTERING_WORLD" then
        reviseCast(v,event,...)
    end
    if not casting[event] then reviseTot(v) end
    if not event or event=="PLAYER_TARGET_CHANGED" or event=="PLAYER_ENTERING_WORLD" or event=="UNIT_EXITED_VEHICLE" then
        reviseSignals(v)
    end
end

function A.Prepare(c,ts)
    c.extras=c.extras or build(c.root)
    c.extras.ts=ts
    if not c.extras.zero and C_DurationUtil and C_DurationUtil.CreateDuration then
        c.extras.zero=C_DurationUtil.CreateDuration()
    end
    layout(c,c.extras)
end
function A.Use(c,enabled)
    local v=c.extras
    if not v then return end
    if not enabled then
        if v.listener then v.listener:UnregisterAllEvents() end
        v.active=false
        clearCast(v); v.tot.frame:Hide()
        v.threat.frame:Hide(); v.quest.frame:Hide()
        return
    end
    if v.active then
        if not c.fixture and v.testing then v.testing=nil; refresh(v) end
        return
    end
    if not v.listener then v.listener=CreateFrame("Frame") end
    for event in pairs(casting) do v.listener:RegisterUnitEvent(event,target) end
    for _,event in ipairs(other) do v.listener:RegisterEvent(event) end
    v.listener:RegisterUnitEvent("UNIT_TARGET",target)
    v.listener:RegisterUnitEvent("UNIT_ENTERED_VEHICLE","player")
    v.listener:RegisterUnitEvent("UNIT_EXITED_VEHICLE","player")
    v.listener:RegisterEvent("PLAYER_TARGET_CHANGED")
    v.listener:RegisterEvent("PLAYER_ENTERING_WORLD")
    v.listener:RegisterEvent("QUEST_LOG_UPDATE")
    v.listener:RegisterUnitEvent("UNIT_CLASSIFICATION_CHANGED",target)
    v.listener:RegisterUnitEvent("UNIT_THREAT_LIST_UPDATE",target)
    v.listener:RegisterUnitEvent("UNIT_THREAT_SITUATION_UPDATE","player",target)
    v.listener:SetScript("OnEvent",function(_,event,unit,...)
        if c.fixture then return end
        if event=="QUEST_LOG_UPDATE" or event=="UNIT_CLASSIFICATION_CHANGED" or event=="UNIT_THREAT_LIST_UPDATE"
            or event=="UNIT_THREAT_SITUATION_UPDATE" then
            if public(UnitInVehicle("player"))~=true then reviseSignals(v) end
            return
        end
        if not casting[event] and event~="UNIT_TARGET" and event~="UNIT_ENTERED_VEHICLE" and event~="UNIT_EXITED_VEHICLE"
            and event:match("^UNIT_") and public(unit)~=secondary then return end
        refresh(v,event,unit,...)
    end)
    v.active=true
    refresh(v)
end

function A.Sample(v,sample)
    if not v then return end
    clearCast(v)
    v.tot.frame:Hide()
    v.testing=true
    v.threat.frame:Hide(); v.quest.frame:Hide()
    if not sample then return end
    showThreat(v.threat,sample.threat,sample.percent)
    v.quest.frame:SetShown(sample.quest==true)
    if sample.cast then
        local p=v.cast
        text(p.name,sample.spell,"Magia de exemplo"); icon(p.icon,sample.icon)
        castStyle(p,sample.cast,sample.cast=="shield")
        p.bar:Hide()
        if v.zero then
            pcall(p.bar.SetTimerDuration,p.bar,v.zero,Enum.StatusBarInterpolation.Immediate,Enum.StatusBarTimerDirection.ElapsedTime)
        end
        p.bar:SetMinMaxValues(0,1)
        p.bar:SetValue(sample.progress or .6)
        p.bar:SetShown(sample.progress~=false)
        p.frame:Show()
    end
    if sample.tot then
        local p=v.tot
        p.name:SetText(sample.name or "Guardião do cais")
        p.note:SetText(sample.tot=="dead" and "Morto" or "Alvo do alvo")
        p.you:SetText("Você"); p.you:SetAlpha(sample.tot=="you" and 1 or 0)
        p.note:SetAlpha(sample.tot=="you" and 0 or 1)
        p.icon:SetTexture(sample.portrait); p.icon:SetDesaturated(sample.tot=="dead")
        p.bar:SetValue(sample.tot=="dead" and 0 or .72)
        p.bar:Show(); p.frame:Show()
    end
end

function A.Capture(c)
    local v=c.extras
    if not v.capture then
        v.capture=CreateFrame("Frame",nil,c.root)
        v.capture:EnableMouse(false)
    end
    local block=addon.ActionBarsUI.Block()
    local player=addon.PlayerFrameUI and addon.PlayerFrameUI.Bounds()
    local g=c.geometry
    local left=player and player.left or block and block.left or g.left
    local right=math.max(v.bounds.left+v.bounds.width,g.left+g.width+(g.reach and g.reach.right or 0))
    local bottom=g.top+g.height
    K.anchor(v.capture,UIParent,left,v.bounds.top,right-left,bottom-v.bounds.top)
    return v.capture
end
