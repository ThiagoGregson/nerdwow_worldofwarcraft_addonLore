local _,addon=...
local V,K={},addon.Window.Kit
addon.ActionView=V

local function plate(view)
    view.leather=K.roundRect(view.frame,"BACKGROUND",-4)
    view.edge=K.ringRect(view.frame,"BORDER",0,"ring9_1")
end
function V.Dock(view)
    plate(view)
    view.grain=K.texture(view.frame,"BACKGROUND",-2,"grain","REPEAT","REPEAT")
    view.seam=K.ringRect(view.frame,"BORDER",1,"ring9_1")
    view.gem=K.texture(view.frame,"OVERLAY",1)
    view.gem:SetRotation(math.pi/4)
    view.page=K.label(view.frame)
end
function V.Tray(row)
    plate(row)
end
local function cooldown(parent)
    local cd=CreateFrame("Cooldown",nil,parent,"CooldownFrameTemplate")
    cd:SetAllPoints()
    cd:SetDrawEdge(false)
    cd:SetHideCountdownNumbers(false)
    cd:EnableMouse(false)
    return cd
end
function V.Button(b)
    b.icon=K.texture(b.frame,"ARTWORK",0)
    b.icon:SetTexCoord(.075,.925,.075,.925)
    b.cd=cooldown(b.frame)
    b.charge=cooldown(b.frame)
    b.charge:SetDrawSwipe(false)
    b.charge:SetDrawEdge(true)
    b.charge:SetHideCountdownNumbers(true)
    local face=CreateFrame("Frame",nil,b.frame)
    face:SetAllPoints()
    face:SetFrameLevel(b.charge:GetFrameLevel()+2)
    b.edge=K.ringRect(face,"BORDER",0,"ring3_1")
    b.glow=K.texture(face,"ARTWORK",1)
    b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.glow:SetBlendMode("ADD")
    b.key,b.count,b.seconds=K.label(face),K.label(face),K.label(face)
    for _,label in ipairs({b.key,b.count,b.seconds}) do
        local shade=K.texture(face,"ARTWORK",-1)
        shade:SetPoint("TOPLEFT",label,"TOPLEFT",-1,0)
        shade:SetPoint("BOTTOMRIGHT",label,"BOTTOMRIGHT",1,0)
        K.tint(shade,"090711",.92)
    end
    if b.command then
        b.arrowBg=K.texture(face,"OVERLAY",2)
        b.arrow=K.texture(face,"OVERLAY",3,"arrowUp")
        b.arrow:Hide(); b.arrowBg:Hide()
    end
    b.key:SetPoint("TOPRIGHT",-3,-1)
    b.count:SetPoint("BOTTOMRIGHT",-3,1)
    b.seconds:SetPoint("CENTER")
    b.key:SetJustifyH("RIGHT")
    b.count:SetJustifyH("RIGHT")
    b.grid=CreateFrame("Frame",nil,b.frame)
    b.grid:SetAllPoints()
    b.dashes={}
    for i=1,16 do b.dashes[i]=K.texture(b.grid) end
    b.frame:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square","ADD")
    b.frame:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
end
local function font(ts,label)
    ts.font(label,"number","ffffff")
    label.nerdContrastBg="090711"
    label:SetWordWrap(false)
    label:SetShadowColor(0,0,0,1)
    label:SetShadowOffset(1,-1)
    local path,size=label:GetFont()
    label:SetFont(path,size,"OUTLINE")
end
function V.Arrow(b,show,open)
    if not b.arrow or not show and not b.arrow:IsShown() then return end
    b.arrow:SetShown(show==true)
    b.arrowBg:SetShown(show==true)
    b.arrowOpen=show and open==true or false
    K.tint(b.arrow,b.arrowOpen and "ffffff" or b.arrowColor,1)
    K.tint(b.arrowBg,b.arrowOpen and b.arrowAccent or "090711",.98)
end
local function buttonLayout(b,s,t,ts)
    if b.arrow then
        local edge=math.ceil(math.max(s*.29,13/UIParent:GetEffectiveScale()))
        b.arrowColor=t.metalHi or t.metal
        b.arrowAccent=t.accent or t.metal
        K.anchor(b.arrowBg,b.frame,(s-edge)/2-1,0,edge+2,edge+1)
        K.anchor(b.arrow,b.frame,(s-edge)/2,0,edge,edge)
    end
    b.frame:SetSize(s,s)
    K.anchor(b.icon,b.frame,s*.055,s*.055,s*.89,s*.89)
    b.edge.Place(0,0,s,s,.12*s,.048*s)
    b.metal=t.metal
    K.anchor(b.glow,b.frame,-.35*s,-.35*s,1.7*s,1.7*s)
    font(ts,b.key); font(ts,b.count); font(ts,b.seconds)
    font(ts,b.cd:GetCountdownFontString())
    for i,dash in ipairs(b.dashes) do
        local x=.16+((i-1)%4)*.18
        local y=(i-1)%8<4 and .16 or .84
        if i<=8 then K.anchor(dash,b.frame,x*s,y*s,.11*s,1)
        else K.anchor(dash,b.frame,y*s,x*s,1,.11*s) end
        K.tint(dash,t.metalHi or t.metal,.58)
    end
end

V.ButtonLayout=buttonLayout
function V.RefreshMenus(root)
    local start=addon.MeasureCPU and debugprofilestop()
    addon.ActionFlyouts.Refresh(root.frame,root.side,root.theme,root.typesetter)
    if start then addon.MeasureCPU("menus",start) end
end
function V.Layout(root,rows,count,settings,dock)
    local sizes=addon.FontAPI.Scale(settings.Read("textSize"))
    local ts=K.Typesetter(function() return sizes end)
    local t=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),nil,addon.DialogueThemes.Fixed(settings.Get()))
    local width,height=UIParent:GetWidth(),UIParent:GetHeight()
    local unit=math.min(width,height*3440/1440)/100
    local side=math.ceil(math.max(36/UIParent:GetEffectiveScale(),sizes.number*2.65,sizes.body*addon.Typography.CLICK,
        math.min(unit*2.02*settings.Read("interfaceScale")/100,width/17)))
    root.side,root.theme,root.typesetter=side,t,ts
    local ok,fault=addon.DiagnosticAPI.Try(V.RefreshMenus,root)
    if not ok then
        if fault.message=="font_pending" then error("font_pending",0) end
        addon.DiagnosticAPI.Record("interface","action_button_failed",fault,{stage="flyout"})
    end
    local gap,pad=side*.08,side*.07
    local tw,th=side*12+11*gap+2*pad,side+2*pad
    local step=th+side*.11
    local w,h=tw+side*1.24,th+(count-1)*step+side*.6
    K.anchor(root.frame,UIParent,(width-w)/2,(dock and dock.top or height-.9*unit)-h,w,h)
    root.leather.Place(0,0,w,h,.32*side)
    root.leather.Color(t.cover1,1,t.cover2,1)
    K.anchor(root.grain,root.frame,4,4,w-8,h-8)
    root.grain:SetTexCoord(0,w/180,0,h/180)
    root.edge.Place(0,0,w,h,.32*side,side*.056)
    root.edge.Color(t.metal,1)
    root.seam.Place(4,4,w-8,h-8,.24*side,1)
    root.seam.Color(t.metalHi or t.metal,.52)
    K.anchor(root.gem,root.frame,w/2-.09*side,h-.24*side,.18*side,.18*side)
    K.vertical(root.gem,t.metalHi or t.metal,1,t.accent or t.metal,1)
    font(ts,root.page)
    root.page:ClearAllPoints()
    root.page:SetPoint("CENTER",root.frame,"BOTTOMLEFT",side*.34,side*.3+th/2)
    for n,row in ipairs(rows) do
        row.frame:SetShown(n<=count)
        K.anchor(row.frame,root.frame,(w-tw)/2,h-.3*side-th-(n-1)*step,tw,th)
        row.leather.Place(0,0,tw,th,.16*side)
        row.leather.Color("090711",1,"20172b",1)
        row.edge.Place(0,0,tw,th,.16*side,1)
        row.edge.Color(t.metal,.55)
        for i,b in ipairs(row.buttons) do
            K.anchor(b.frame,row.frame,pad+(i-1)*(side+gap),pad,side,side)
            buttonLayout(b,side,t,ts)
        end
    end
    root.exit:SetSize(side,side)
    root.exit:SetPoint("BOTTOMLEFT",root.frame,"BOTTOMRIGHT",gap,0)
end

function V.Tint(b,far,mana,usable)
    if far then b.icon:SetVertexColor(1,.32,.27)
    elseif mana then b.icon:SetVertexColor(.35,.52,1)
    elseif usable==false then b.icon:SetVertexColor(.48,.48,.48)
    else b.icon:SetVertexColor(1,1,1) end
    K.ink(b.key,far and "ff9487" or "fff8ed")
end
function V.Paint(b,icon,key,count,active,proc,auto,grid,seconds)
    b.grid:SetShown(not icon and grid==true)
    b.icon:SetShown(icon~=nil)
    b.edge.SetShown(icon~=nil)
    b.key:SetText((icon or grid) and key or "")
    b.count:SetText(count)
    b.seconds:SetText(seconds or "")
    b.glow:SetShown(proc==true or auto==true)
    if icon then
        b.icon:SetTexture(icon)
        b.edge.Color(active and "74ff98" or auto and "ff8675" or b.metal,1)
        K.tint(b.glow,proc and "ffcf45" or "ff5346",1)
    end
end
