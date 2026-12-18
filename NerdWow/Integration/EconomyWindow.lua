local _, addon = ...
local UI = { ROOT = "NerdWowEconomy" }
addon.EconomyUI = UI
local API, Economy, Kit = addon.EconomyAPI, addon.Economy, addon.Window.Kit
local st = { tab = 1, mode = 1, offset = 0, column = 1, focus = 1, query = "" }
local ui = {}
local TABS = { "Personagem", "Conta", "Projetos" }
local MODES = { "Ouro", "Moedas", "Reputação" }
local KEYS = { "gold", "currencies", "reputations" }
local TITLE, NA = "Personagens e economia", "—"
local PIECE = "economy"
local COPPER_PER_GOLD = 10000
local UTF8 = "[%z\1-\127\194-\244][\128-\191]*"

local function combat() return InCombatLockdown and InCombatLockdown() == true end
local function read(key) return st.settings.Read(key) end
local function speak(value) addon.Window.SpeakFocus(read("orgSpeak"), value) end
local function safe(fn, ...)
    local ok, fault = addon.DiagnosticAPI.Try(fn, ...)
    if not ok then addon.DiagnosticAPI.Record("interface", "economy_window_failed", fault, { stage = "economy" }) end
    return ok
end

function UI.Bounds(width, height)
    local unit = math.min(width, height * 3440 / 1440) / 100
    local cardUnit = math.max(unit, 17)
    local w = math.min(46 * cardUnit + 1.24 * unit, width * .9)
    local h = math.min(30 * cardUnit + 1.24 * unit, 34 * unit, height * .68)
    return { left = width - w - unit * 2.2, top = height - h - unit * 14.8, width = w, height = h }
end

addon.Pieces.Register({ id = PIECE, title = TITLE, chapter = "bag", anchor = "BOTTOMRIGHT",
    bounds = UI.Bounds, area = addon.AccountItemsUI.Area })

function UI.Geometry(width,height,scale,percent)
    local row=height/11.7*math.min(1,(percent or 100)/130)
    local pad,gap=row*.31,row*.15
    local w=width-2*pad
    local tab=row*1.02
    return {pad=pad,gap=gap,w=w,height=height,scale=scale,split=(w-gap)/2,
        row=row,tab=tab,top=tab+gap,capacity=6}
end

-- Controles recicláveis das janelas da conta. Cada janela mantém seu próprio foco e conjunto de quadros.
function addon.Window.AccountControls(UI, st, ui, safe, speak, stage)
    local function build()
        if ui.root then return end
        local root = CreateFrame("Frame", UI.ROOT, UIParent)
        root:Hide()
        root:SetAllPoints(UIParent)
        root:SetFrameStrata("HIGH")
        root:SetScript("OnKeyDown", function(self, key) safe(UI.Key, self, key) end)
        if UISpecialFrames then table.insert(UISpecialFrames, UI.ROOT) end
        ui.root = root
        ui.win = addon.Window.New(root, { Piece=stage, Settings = st.settings, Close = function() UI.Toggle(false) end,
            Error = function(fault, stage)
                addon.DiagnosticAPI.Record("interface", stage.."_window_failed", fault, { stage = stage })
            end })
        local body = ui.win.body
        body:EnableMouseWheel(true)
        body:SetScript("OnMouseWheel", function(_, delta) UI.Scroll(-delta * 3) end)
        ui.objects = {}
        local search = CreateFrame("EditBox", nil, body, "InputBoxTemplate")
        search:SetAutoFocus(false)
        search:SetMaxLetters(64)
        search:SetScript("OnTextChanged", function(self, user)
            if user and not combat() then
                st.query, st.offset = self:GetText(), 0
                UI.Refresh()
            end
        end)
        search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        search:SetScript("OnEditFocusGained", function() UI.Refresh() end)
        search:SetScript("OnEditFocusLost", function() if ui.root:IsShown() then UI.Refresh() end end)
        ui.search = search
        root:SetScript("OnHide", function() search:ClearFocus(); ui.win.Hide() end)
    end

    local function object(kind)
        local list = ui.objects[kind]
        if not list then list = {}; ui.objects[kind] = list end
        local index = (ui.used[kind] or 0) + 1
        ui.used[kind] = index
        local o = list[index]
        if o then return o end
        local body = ui.win.body
        if kind == "label" then
            o = Kit.label(body, "OVERLAY")
            o:SetJustifyH("LEFT")
        elseif kind == "panel" then
            o = Kit.roundRect(body, "BACKGROUND", 0, 1)
        elseif kind == "bar" then
            o = Kit.texture(body, "ARTWORK", 0)
        elseif kind == "line" then
            o = body:CreateLine(nil,"ARTWORK",nil,1)
        elseif kind == "portrait" then
            o = Kit.ringRect(body,"OVERLAY",1,"ring9_1")
        elseif kind == "button" then
            o = CreateFrame("Button", nil, body)
            o.bg = Kit.roundRect(o, "BACKGROUND", 0, 1)
            o.label = Kit.label(o, "OVERLAY")
            o.label:SetJustifyH("CENTER")
            o.icon = o:CreateTexture(nil, "ARTWORK")
            o:SetScript("OnClick", function(self)
                if self.action and not combat() then
                    st.focus = self.index
                    safe(self.action)
                end
            end)
            o:SetScript("OnEnter", function(self)
                if not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                if self.itemLink and GameTooltip.SetHyperlink then GameTooltip:SetHyperlink(self.itemLink) end
                GameTooltip:AddLine(self.description, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            o:SetScript("OnLeave", function(self)
                if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            end)
        end
        list[index] = o
        return o
    end

    local function fit(fs, value, role, width, color)
        local ts = st.typeset
        if ts.line(fs, value, role, color) <= width then return end
        local letters = {}
        for letter in value:gmatch(UTF8) do letters[#letters + 1] = letter end
        local low, high = 0, #letters - 1
        while low < high do
            local mid = math.floor((low + high + 1) / 2)
            if ts.line(fs, table.concat(letters, "", 1, mid) .. "…", role, color) <= width then low = mid
            else high = mid - 1 end
        end
        ts.line(fs, table.concat(letters, "", 1, low) .. "…", role, color)
    end

    local function label(value, x, y, width, role, color)
        local fs = object("label")
        fit(fs, value, role or "winRow", width, color or st.theme.ink)
        Kit.anchor(fs, ui.win.body, x, y)
        return fs
    end

    local function panel(x, y, w, h)
        local bg = object("panel")
        bg.Place(x, y, w, h, st.geometry.pad * .45)
        Kit.card(bg,st.theme)
        bg.SetShown(true)
        return bg
    end

    -- Pintura do kit de um botão: chip, primário, plano ou o padrão (realce do tema). Texturas sem pintura são
    -- brancas (WHITE8X8): nenhum botão aparece antes de passar por aqui.
    local function paint(b, focused)
        if b.accountStyle then Kit.accountPaint(b,st.theme,focused)
        elseif b.primary then b.bg.Color(st.theme.fx2 or st.theme.glow,focused and .95 or .75,st.theme.fx1 or st.theme.glow,.67)
        elseif b.chip then Kit.chip(b.bg,st.theme,b.selected,focused)
        elseif b.flat and not focused then b.bg.Color("ffffff",.015)
        else b.bg.Color(st.theme.fx2 or st.theme.glow,focused and .48 or (b.selected and .2 or .045)) end
    end

    local function button(value, x, y, w, h, action, selected, description, icon)
        local b = object("button")
        if b.accountExtras then for _,part in pairs(b.accountExtras) do part:Hide() end end
        if b.accountPill then b.accountPill.SetShown(false) end
        if b.accountIconBg then b.accountIconBg.SetShown(false) end
        if b.accountBorder then b.accountBorder.SetShown(false) end
        b.accountStyle=nil
        b.accountStar=nil
        b.accountDisabled=nil
        if b.SetEnabled then b:SetEnabled(true) end
        b.objective=nil
        b.itemLink,b.primary,b.flat,b.chip,b.row,b.detail=nil,nil,nil,nil,nil,nil
        if b.track then b.track:Hide(); b.fill:Hide() end
        if b.star then b.star:Hide() end
        b.action, b.description = action, description or value
        b.index = #st.controls + 1
        st.controls[b.index] = b
        b.selected = selected
        -- Pintado na mesma chamada em que aparece (o jogo só desenha depois do script), antes de medir o texto (fit).
        b:Show()
        Kit.anchor(b, ui.win.body, x, y, w, h)
        b.bg.Place(0, 0, w, h, st.geometry.pad * .42)
        paint(b, false)
        local inset = st.geometry.pad * .25
        local textLeft = inset
        b.icon:SetShown(icon ~= nil)
        if icon then
            local size = h * .66
            Kit.symbol(b.icon,icon)
            Kit.anchor(b.icon, b, inset, (h - size) * .5, size, size)
            textLeft = inset * 2 + size
        end
        local textWidth = w - textLeft - inset
        if value=="" or textWidth<=0 then
            b.label:SetText(""); b.label:Hide()
        else
            fit(b.label, value, "winRow", textWidth, st.theme.ink)
            b.label:SetJustifyH(icon and "LEFT" or "CENTER")
            b.label:SetJustifyV("MIDDLE")
            Kit.anchor(b.label, b, textLeft, 0, textWidth, h)
        end
        b:Show()
        return b
    end

    local function paintFocus(announce)
        ui.win.controls=st.controls
        st.focus = math.min(st.focus, #st.controls)
        for index, b in ipairs(st.controls) do
            local focused = index == st.focus and st.keyboard
            paint(b, focused)
            if focused and announce then speak(b.description) end
        end
    end

    return build, object, fit, label, panel, button, paintFocus
end
local build, object, fit, label, panel, button, paintFocus =
    addon.Window.AccountControls(UI, st, ui, safe, speak, PIECE)

local function bar(x, y, w, h, color, alpha)
    local texture = object("bar")
    Kit.anchor(texture, ui.win.body, x, y, math.max(1, w), h)
    texture:SetColorTexture(1, 1, 1, 1)
    Kit.tint(texture, color, alpha)
    texture:Show()
    return texture
end

local function count(n)
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
    return tostring(n)
end

local function duration(seconds)
    if not seconds then return NA end
    local days,hours,minutes=math.floor(seconds/86400),math.floor(seconds/3600)%24,math.floor(seconds/60)%60
    if days>0 then return string.format("%d d %d h",days,hours) end
    return string.format("%d h %d min",hours,minutes)
end

local function currencyText(c)
    local value = count(c.quantity)
    if c.limit > 0 then
        if c.earned then value = value .. " · " .. count(c.earned) end
        value = value .. " / " .. count(c.limit)
    end
    if c.weeklyLimit > 0 then return value .. " · " .. count(c.weekly) .. " / " .. count(c.weeklyLimit) .. " semanal" end
    return value
end

local function native(mode, id)
    if not st.fixture and API.OpenNative(mode, id) then UI.Toggle(false) end
end

local parts=Kit.AccountComponents(st,ui,button,fit,label,panel)
local GOLD="ffd479"
local COIN="Interface\\MoneyFrame\\UI-GoldIcon"
local SILVER="Interface\\MoneyFrame\\UI-SilverIcon"
local COPPER="Interface\\MoneyFrame\\UI-CopperIcon"

local function coin(value,icon)
    return count(value).." |T"..icon..":0|t"
end

local function coins(value,full)
    if value==nil then return NA end
    local sign=value<0 and "−" or ""
    value=math.abs(value)
    local gold=coin(math.floor(value/COPPER_PER_GOLD),COIN)
    if not full then return sign..gold end
    return sign..gold.."  "..coin(math.floor(value/100)%100,SILVER).."  "..coin(value%100,COPPER)
end

local function region(name,part,y,h,column)
    st.regions[#st.regions+1]={name=name,part=part}
    if column then
        local flow=st.flow[column]
        flow[#flow+1]={top=y,bottom=y+h}
    end
end

local function card(name,x,y,w,h,column)
    region(name,parts.panel(x,y,w,h,name).c[1],y,h,column)
    return y+h+st.geometry.gap
end

local function chart(points,x,y,w,h)
    local first,last,low,high
    for _,p in ipairs(points) do
        if p.gold~=nil then
            first,last=first or p,p
            low,high=math.min(low or p.gold,p.gold),math.max(high or p.gold,p.gold)
        end
    end
    if not first then
        region("historico",label("Histórico ainda indisponível",x,y,w,"winRowNote"))
        return
    end
    bar(x,y+h,w,1,st.theme.inkSoft,.28)
    local priorX,priorY
    local range=math.max(high-low,1)
    for _,p in ipairs(points) do
        if p.gold~=nil then
            local px=x+(w-4)*(p.day-first.day)/math.max(1,last.day-first.day)+2
            local py=y+h*(.88-(high==low and .38 or .76*(p.gold-low)/range))
            local chartInk="9ff5b8"
            local dot=bar(px-2,py-2,4,4,chartInk,p.observed and 1 or .6)
            st.chartPoints[#st.chartPoints+1]=dot
            if priorX then
                local line=object("line")
                line:SetStartPoint("TOPLEFT",ui.win.body,priorX,-priorY)
                line:SetEndPoint("TOPLEFT",ui.win.body,px,-py)
                local red,green,blue=Kit.rgb(chartInk)
                line:SetColorTexture(red,green,blue,.84)
                line:SetThickness(math.max(1,st.geometry.scale*1.4)); line:Show()
                st.chartLines[#st.chartLines+1]=line
            end
            priorX,priorY=px,py
        end
    end
    region("historico",st.chartPoints[1])
    label(date("!%d/%m",first.day*Economy.DAY),x,y+h+2,w*.32,"winRowNote",st.theme.inkSoft)
    if first~=last then
        local stamp=label(date("!%d/%m",last.day*Economy.DAY),x,y+h+2,w*.32,"winRowNote",st.theme.inkSoft)
        Kit.anchor(stamp,ui.win.body,x+w-stamp:GetWidth(),y+h+2)
    end
end

local function icon(asset,x,y,size)
    local tex=object("bar")
    Kit.symbol(tex,asset,"ffffff"); Kit.anchor(tex,ui.win.body,x,y,size,size); tex:Show()
    return tex
end

local function currencyCell(c,x,y,w,h)
    local b=parts.action(c.name,x,y,w,h,function() native("currencies",c.id) end,false,c.icon or "icon_i_ck_cash")
    local start=h*.80
    fit(b.label,c.name,"winRowNote",w-start-4,st.theme.ink)
    Kit.anchor(b.label,b,start,h*.04)
    local limit=c.limit>0 and c.limit or c.weeklyLimit
    local progress=c.limit>0 and (c.earned or c.quantity) or c.weekly
    local capped=limit>0
    local alert=capped and progress/limit>=.9
    local line=count(c.quantity)
    if capped then
        local cappedText=c.earned or c.limit==0
        line=line..(cappedText and " · "..count(progress) or "").." / "..count(limit)..(c.limit==0 and " sem." or "")
    end
    b.description=c.name.." · "..currencyText(c)..(alert and " · Perto do limite" or "")
    label(line..(alert and "  !" or ""),x+start,y+h*.56,w-start-3,"winCount",alert and GOLD or st.theme.ink)
    if capped then Kit.meter(b,start,h*.94,w-start-h*.15,math.max(1,h*.045),progress/limit,alert and GOLD or st.theme.glow) end
end

local function character(data,g)
    local me=data.me
    if not me then
        region("personagem",label("Dados disponíveis após entrar no personagem.",g.pad,g.top,g.w))
        return 0
    end
    local e,r,p=me.economy,g.row,g.pad
    local x,rx,half=p,p+g.split+g.gap,g.split
    local top=g.top
    local y=card("personagem",x,top,half,r*3.05,"left")
    local ring=r*1.64
    local color=Kit.classColor(me.class) or st.theme.metal
    local portrait=icon(me.portrait or (me.class and Kit.classIcon(me.class)) or "icon_n_user",x+p,top+p,ring)
    if not st.fixture and SetPortraitTexture then SetPortraitTexture(portrait,"player") end
    region("retrato",portrait)
    local outline=object("portrait")
    outline.Place(x+p,top+p,ring,ring,ring*.5,math.max(1,g.scale*1.5))
    outline.Color(color,.95); outline.SetShown(true)
    local nameX=x+p+ring+r*.30
    local nameW=x+half-p-nameX
    local function detail(value,offset,role,ink)
        return label(value,nameX,top+r*offset,nameW,role,ink)
    end
    local name=me.title and me.title~="" and (me.title:find(" $") and me.title..me.name or me.name.." "..me.title) or me.name
    st.bodyFont=detail(name,.30,"winNav",color)
    detail((me.guild and "<"..me.guild.."> · " or "")..(me.realm or NA),.82,"winRowNote",st.theme.inkSoft)
    local identity={"Nível "..(me.level or NA),e.race or NA,e.className or NA}
    if me.specialization then identity[#identity+1]=me.specialization end
    detail(table.concat(identity," · "),1.21,"winRowNote",st.theme.ink)
    detail(me.zone and "Em "..me.zone or "Local indisponível",1.59,"winRowNote",st.theme.inkSoft)
    if me.level then parts.action(tostring(me.level),x+p+ring*.27,top+p+ring*.79,ring*.48,r*.45,nil,true) end
    local tile=(half-2*p-g.gap*2)/3
    local stats={{"Nível de item",e.itemLevel and string.format("%.1f",e.itemLevel) or NA},
        {"Tempo jogado",duration(e.played and e.played.total)},{"Neste nível",duration(e.played and e.played.level)}}
    for i,stat in ipairs(stats) do
        local tx=x+p+(i-1)*(tile+g.gap)
        local statCard=panel(tx,top+r*2.10,tile,r*.74)
        region("estatistica_"..i,statCard.c[1])
        label(stat[1],tx+g.gap,top+r*2.11,tile-g.gap*2,"winRowNote",st.theme.inkSoft)
        label(stat[2],tx+g.gap,top+r*2.55,tile-g.gap*2,"winCount",st.theme.ink)
    end

    local list={}
    for _,c in pairs(e.currencies or {}) do if not c.inactive then list[#list+1]=c end end
    table.sort(list,function(a,b)
        if a.order or b.order then return (a.order or math.huge)<(b.order or math.huge) end
        if a.name==b.name then return a.id<b.id end
        return a.name<b.name
    end)
    local slot=(half-2*p-g.gap)/2
    local maxOffset=math.max(0,math.ceil(#list/2)-3)
    st.offset=math.min(st.offset,maxOffset)
    local shown=math.min(6,#list-st.offset*2)
    local currH=r*(1.45+math.max(1,math.ceil(shown/2))*.91)
    local currY=y
    y=card("moedas",x,y,half,currH,"left")
    label("MOEDAS",x+p,currY+r*.18,half-2*p,"winGroup",st.theme.inkSoft)
    if shown<=0 then label("Nenhuma moeda registrada",x+p,currY+r*.80,half-2*p,"winRowNote",st.theme.inkSoft) end
    for i=1,shown do
        currencyCell(list[st.offset*2+i],x+p+(i-1)%2*(slot+g.gap),currY+r*.68+math.floor((i-1)/2)*r*.91,slot,r*.82)
    end
    parts.action("Ver todas as moedas ("..#list..")",x+p,currY+currH-r*.64,half-2*p,r*.49,function() native("currencies") end)

    local reps={Economy.Closest(e.reputations)}
    local repY=y
    card("reputacao",x,y,half,r*(.82+math.max(1,#reps)*.68),"left")
    label("REPUTAÇÃO · PRÓXIMO NÍVEL",x+p,repY+r*.15,half*.59-p,"winGroup",st.theme.inkSoft)
    parts.action("Ver todas as facções",x+half*.60,repY+r*.07,half*.40-p,r*.48,function() native("reputations") end)
    if #reps==0 then label("Nenhum progresso registrado",x+p,repY+r*.67,half-2*p,"winRowNote",st.theme.inkSoft) end
    for i,rep in ipairs(reps) do
        local partY=repY+r*(.63+(i-1)*.68)
        local fraction=rep.progress/rep.limit
        local h=r*.59
        local b=parts.action(rep.name,x+p,partY,half-2*p,h,function() native("reputations",rep.id) end,false,rep.icon or "icon_i_mm_ach")
        local status=rep.label.." · "..math.floor(fraction*100+.5).."%"
        local statusW=st.typeset.line(b.label,status,"winCount")+r*.26
        fit(b.label,rep.name,"winRowNote",half-2*p-h-statusW,st.theme.ink); Kit.anchor(b.label,b,h*.76,0)
        label(status,x+half-p-statusW,partY,statusW,"winCount",st.theme.inkSoft)
        Kit.meter(b,h*.76,h*.88,half-2*p-h,math.max(1,g.scale),fraction,st.theme.glow)
    end

    local ry=card("ouro",rx,top,half,r*4.79,"right")
    local width=half-2*p
    label("OURO DE "..me.name,rx+p,top+r*.19,width,"winGroup",st.theme.inkSoft)
    label(coins(e.gold,true),rx+p,top+r*.68,width,"winStat",GOLD)
    local delta=data.loginGold and e.gold and e.gold-data.loginGold
    region("variacao",label(delta and ((delta>0 and "+" or "")..coins(delta,true).." nesta sessão") or "Variação da sessão indisponível",
        rx+p,top+r*1.34,width,"winRowNote",delta and delta<0 and "ff9a96" or "9ff5b8"))
    chart(Economy.History(e,Economy.Day(data.at)),rx+p,top+r*2.0,width,r*1.22)
    local totals={{"Banco do Bando de Guerra",data.warband},{"Total da conta"..(data.total and not data.complete and " · parcial" or ""),data.total}}
    for i,entry in ipairs(totals) do
        local rowY=top+r*(3.69+(i-1)*.51)
        label(entry[1],rx+p,rowY,width*.64,"winRowNote",st.theme.inkSoft)
        local value=label(coins(entry[2]),rx+p+width*.64,rowY,width*.36,"winCount",GOLD)
        Kit.anchor(value,ui.win.body,rx+p+width-value:GetWidth(),rowY)
        region(i==1 and "banco" or "total",value)
    end
    card("projetos",rx,ry,half,r*1.37,"right")
    label("PROJETO MAIS PERTO",rx+p,ry+r*.20,width,"winGroup",st.theme.inkSoft)
    label("Nenhum projeto ainda",rx+p,ry+r*.70,width,"winRowNote",st.theme.inkSoft)
    return maxOffset
end

local function account(data,g)
    local mode,r=KEYS[st.mode],g.row
    local chars,filtered=data.characters,{}
    local query=addon.ItemSearch.Fold(st.query)
    for _,char in ipairs(chars) do
        local name=table.concat({char.name,char.realm or "",char.economy.className or char.class or "",char.economy.race or ""}," ")
        if query=="" or addon.ItemSearch.Fold(name):find(query,1,true) then filtered[#filtered+1]=char end
    end
    if mode=="gold" then
        table.sort(filtered,function(a,b)
            local x,y=a.economy.gold or -1,b.economy.gold or -1
            if x~=y then return x>y end
            if a.name==b.name then return a.guid<b.guid end
            return a.name<b.name
        end)
    end
    local x,y,w,p=g.pad,g.top,g.w,g.pad
    local tile=(w-2*g.gap)/3
    local summaries={{"Ouro da conta"..(data.total and not data.complete and " · parcial" or ""),coins(data.total)},
        {"Bando de Guerra",coins(data.warband)},{"Personagens",tostring(data.count or #chars)}}
    for i,entry in ipairs(summaries) do
        local left=x+(i-1)*(tile+g.gap)
        local bg=parts.panel(left,y,tile,r*1.06,"resumo"..i)
        if i==1 then region("total",bg.c[1],y,r*1.06,"left") else
            region(i==2 and "banco" or "resumo",bg.c[1])
        end
        label(entry[1],left+p,y+r*.13,tile-2*p,"winGroup",st.theme.inkSoft)
        label(entry[2],left+p,y+r*.49,tile-2*p,"winNav",i<=2 and GOLD or st.theme.ink)
    end
    y=y+r*1.06+g.gap
    local size=r*.76
    local searchW=w*.40
    st.typeset.font(ui.search,"winRow",st.theme.ink); Kit.search(ui.search,ui.win,x,y,searchW,size,st.theme)
    if st.query=="" and not ui.search:HasFocus() then
        label("Buscar personagem, classe ou reino…",x+size,y+r*.16,searchW-size,"winRowNote",st.theme.ink)
    end
    region("busca",ui.search,y,size,"left")
    local navW=(w-searchW-g.gap*3)/3
    for i,name in ipairs(MODES) do
        parts.action(name,x+searchW+i*g.gap+(i-1)*navW,y,navW,size,function() UI.SetMode(i) end,i==st.mode)
    end

    if not st.columns[mode] then st.columns[mode]=Economy.Columns(chars,mode) end
    local cols=st.columns[mode]
    local visibleCols=math.min(3,#cols)
    st.maxColumn=math.max(1,#cols-visibleCols+1)
    st.column=math.min(st.column,st.maxColumn)
    local nameW=mode=="gold" and w*.43 or w*.37
    local rest=w-nameW
    local colW=rest/math.max(1,visibleCols)
    y=y+size+g.gap
    local head=parts.panel(x,y,w,r*.70,"tabela")
    region("personagens",head.c[1],y,r*.70,"left")
    label("PERSONAGEM",x+p,y+r*.13,nameW-p,"winGroup",st.theme.inkSoft)
    if mode=="gold" then
        for i,headText in ipairs({"Nível · item","Ouro","Último acesso"}) do
            local offsets={0,rest*.24,rest*.62}
            label(headText,x+nameW+offsets[i],y+r*.14,rest-offsets[i],"winGroup",st.theme.inkSoft)
        end
    else
        for n=1,visibleCols do
            local col=cols[st.column+n-1]
            parts.action(col.name,x+nameW+(n-1)*colW,y+r*.06,colW-g.gap,r*.57,function() native(mode,col.id) end)
        end
    end
    y=y+r*.70+g.gap
    if st.maxColumn>1 then
        local prev=parts.action("‹",x,y,r,r*.55,function() UI.Column(-1) end)
        parts.action("›",x+r+g.gap,y,r,r*.55,function() UI.Column(1) end)
        label(st.column.."–"..(st.column+visibleCols-1).." / "..#cols,x+2*r+2*g.gap,y,w-r*3,"winRowNote",st.theme.inkSoft)
        region("colunas",prev,y,r*.55,"left")
        y=y+r*.55+g.gap
    end
    local step=r*1.07+g.gap
    local capacity=math.max(1,math.floor((g.height-y+g.gap)/step))
    local maxOffset=math.max(0,#filtered-capacity)
    st.offset=math.min(st.offset,maxOffset)
    if #filtered==0 or #cols==0 then
        label(#filtered==0 and "Nenhum personagem encontrado." or "Sem dados por personagem.",x+p,y,w-2*p,"winRowNote")
    end
    for i=1,math.min(capacity,#filtered-st.offset) do
        local char=filtered[st.offset+i]
        local e=char.economy
        local at=e.seen or char.updated
        local color=Kit.classColor(char.class) or st.theme.ink
        local row=parts.panel(x,y,w,step-g.gap,"personagem"..i)
        if i==1 then region("registros",row.c[1],y,step-g.gap,"left") else
            local flow=st.flow.left; flow[#flow+1]={top=y,bottom=y+step-g.gap}
        end
        if char.class then icon(Kit.classIcon(char.class),x+p,y+r*.18,r*.68) end
        local tx=x+p+r*.83
        local active=char.guid==data.current
        local nameRoom=nameW-p-r*.86-(active and r*1.15 or 0)
        local summary={char.name,char.realm or NA,"Nível "..(char.level or NA)}
        local b=button(char.name,tx,y+r*.07,nameRoom,r*.51,function() speak(table.concat(summary," · ")) end,active)
        b.flat=true
        local fs=b.label
        fit(fs,char.name,"winNav",nameRoom,color); fs:SetJustifyH("LEFT")
        Kit.anchor(fs,b,0,0)
        if i==1 then st.bodyFont=fs end
        if active then parts.tag("Você",x+nameW-r*1.15,y+r*.16,r,r*.46) end
        label(table.concat({char.realm or NA,e.className or NA}," · "),tx,y+r*.59,nameW-p-r*.86,"winRowNote",st.theme.inkSoft)
        if mode=="gold" then
            summary[#summary+1]=e.gold and (count(math.floor(e.gold/COPPER_PER_GOLD)).." ouro") or "Ouro indisponível"
            if at then summary[#summary+1]="Último acesso "..date("%d/%m/%Y",at) end
            label(tostring(char.level or NA).." · "..(e.itemLevel and string.format("%.1f",e.itemLevel) or NA),
                x+nameW,y+r*.17,rest*.23,"winCount")
            local gx=x+nameW+rest*.24
            label(coins(e.gold),gx,y+r*.13,rest*.36,"winNav",GOLD)
            local peak=cols[1].best
            if e.gold and peak and peak>0 then
                bar(gx,y+r*.77,rest*.33,math.max(1,g.scale*1.5),st.theme.inkSoft,.22)
                bar(gx,y+r*.77,rest*.33*e.gold/peak,math.max(1,g.scale*1.5),GOLD,.85)
            end
            label(at and date("%d/%m/%Y",at) or NA,x+nameW+rest*.62,y+r*.19,rest*.37,"winCount",st.theme.inkSoft)
        else
            for n=1,visibleCols do
                local col=cols[st.column+n-1]
                local value=(e[mode] or {})[col.id]
                local valueX=x+nameW+(n-1)*colW
                local best=value and Economy.Score(mode,value)==col.best
                local caption=value and (mode=="currencies" and count(value.quantity) or value.label) or NA
                summary[#summary+1]=col.name.." "..caption
                label(caption,valueX,y+r*.19,colW-g.gap,"winNav",best and GOLD or st.theme.ink)
                local have=value and (mode=="currencies" and value.quantity or value.progress)
                if have then
                    local limit=value.limit
                    if limit>0 then
                        bar(valueX,y+r*.76,colW-p,math.max(1,g.scale*1.5),st.theme.inkSoft,.22)
                        bar(valueX,y+r*.76,(colW-p)*math.min(1,have/limit),math.max(1,g.scale*1.5),st.theme.glow,.90)
                    end
                end
            end
        end
        b.description=table.concat(summary," · ")
        y=y+step
    end
    return maxOffset
end

-- Só depois do leiaute (UI.Layout define geometria e dados) e com a janela aberta. Na 0.46.0, UI.SetMode chamava
-- render() com a janela fechada e sem leiaute: "EconomyWindow.lua:434: attempt to index local 'g'".
local function render()
    if not st.geometry or not st.data or not ui.root or not ui.root:IsShown() then return end
    ui.used = {}
    st.controls = {}
    parts.begin()
    st.regions,st.flow={}, {left={},right={}}
    st.chartPoints,st.chartLines,st.bodyFont={},{},nil
    local g = st.geometry
    local data=st.data
    local me=data.me
    local n=data.count or #data.characters
    ui.win.AccountHeading(me and (me.name.." · "..(me.realm or NA).." · "..n.." personagens na conta") or n.." personagens na conta",coins(data.total))
    parts.tabs({{title=TABS[1],action=function() UI.SetTab(1) end},
        {title=TABS[2],count=n,action=function() UI.SetTab(2) end},{title=TABS[3],count="0 · Em breve"}},
        g.pad,0,g.w,g.tab,st.tab,read("reduceMotion")~=true)
    ui.search:SetShown(st.tab == 2)
    st.maxOffset = (st.tab == 1 and character or account)(st.data, g) or 0
    for kind, list in pairs(ui.objects) do
        for i = (ui.used[kind] or 0) + 1, #list do
            if kind == "panel" or kind=="portrait" then list[i].SetShown(false) else list[i]:Hide() end
        end
    end
    paintFocus(false)
end

function UI.Refresh() safe(render) end

function UI.Layout()
    if combat() or not ui.root or not ui.root:IsShown() then return end
    local d = addon.DiagnosticAPI.Dimensions(UIParent)
    local size = read("textSize")
    local sizes = addon.FontAPI.Scale(size)
    local placed = addon.Pieces.Place(PIECE, d.viewportWidth, d.viewportHeight, sizes,
        st.pieces and st.pieces() or {}, { scale = read("interfaceScale"), alpha = read("pieceAlpha") })
    if not placed then return end
    local k = placed.scale
    ui.root:SetScale(k)
    ui.root:SetAlpha(placed.alpha or 1)
    local L = addon.WindowLayout.Window(d.viewportWidth / k, d.viewportHeight / k)
    L.x, L.top, L.width, L.height = placed.left / k, placed.top / k, placed.width / k, placed.height / k
    local faction = addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))
    st.theme = addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(), { faction = faction }, addon.DialogueThemes.Fixed(st.settings.Get()))
    st.data = st.fixture or API.Data(st.tab == 2)
    local caption=st.data.total and not st.data.complete and "Ouro da conta · parcial" or "Ouro da conta"
    local layout = ui.win.Render({layout=L,theme=st.theme,sizes=sizes,accountTextSize=size,title=TITLE,
        subtitle="Ouro, moedas e reputação",accountCaption=caption,accountValueColor=GOLD})
    st.typeset=layout.typesetter
    ui.win.SetMotion(read("reduceMotion") ~= true, read("fairyDust") ~= false)
    st.geometry = UI.Geometry(layout.innerWidth,layout.bodyHeight,layout.accountScale,size)
    st.columns = {}
    render()
end

function UI.SetTab(tab)
    if combat() or (tab~=1 and tab~=2) then return end
    if ui.search then ui.search:ClearFocus() end
    st.tab, st.offset, st.focus = tab, 0, tab
    safe(UI.Layout)
    if st.controls then paintFocus(true) end
end

function UI.SetMode(mode)
    if combat() or not MODES[mode] then return end
    st.mode, st.column, st.offset = mode, 1, 0
    render()
end

function UI.Scroll(delta)
    if combat() or not st.maxOffset then return end
    local offset = math.max(0, math.min(st.maxOffset, st.offset + delta))
    if offset ~= st.offset then st.offset = offset; render() end
end

function UI.Column(delta)
    if not st.maxColumn then return end
    st.column = math.max(1, math.min(st.maxColumn, st.column + delta))
    render()
end

function UI.Key(self, key)
    if combat() or not st.geometry or not st.controls or not self:IsShown() or ui.search:HasFocus() then return end
    local handled = true
    st.keyboard = true
    if key == "ESCAPE" then UI.Toggle(false)
    elseif key == "LEFT" or key == "RIGHT" then
        if st.focus <= #TABS then UI.SetTab(3 - st.tab)
        elseif st.tab == 2 and st.focus <= #TABS + #MODES then
            local mode = (st.focus - #TABS - 1 + (key == "LEFT" and -1 or 1)) % #MODES + 1
            st.focus = #TABS + mode
            UI.SetMode(mode)
        elseif st.tab == 2 then UI.Column(key == "LEFT" and -1 or 1)
        else handled = false end
    elseif key == "TAB" then
        local step = IsShiftKeyDown and IsShiftKeyDown() and -1 or 1
        for _=1,#st.controls do
            st.focus=(st.focus-1+step)%#st.controls+1
            if not st.controls[st.focus].accountDisabled then break end
        end
    elseif key == "/" and st.tab == 2 then ui.search:SetFocus()
    elseif key == "UP" or key == "DOWN" or key == "PAGEUP" or key == "PAGEDOWN" then
        local step = (key == "UP" or key == "PAGEUP") and -1 or 1
        UI.Scroll(step * ((key == "PAGEUP" or key == "PAGEDOWN") and st.geometry.capacity or 1))
    elseif key == "ENTER" or key == "SPACE" then
        local b = st.controls[st.focus]
        if b and b.action and not b.accountDisabled then b.action() end
    else handled = false end
    if handled and self:IsShown() then paintFocus(true) end
    self:SetPropagateKeyboardInput(not handled)
end

function UI.Toggle(force)
    if not st.settings or not CreateFrame then return false end
    local open = force
    if open == nil then open = not (ui.root and ui.root:IsShown()) end
    if open then
        if combat() then return false end
        build()
        st.keyboard, st.focus = false, st.tab
        ui.root:Show()
        ui.win.Show()
        ui.root:EnableKeyboard(true)
        ui.root:SetPropagateKeyboardInput(true)
        if not safe(UI.Layout) then
            addon.FontAPI.Watch(function()
                addon.FontAPI.Watch(nil, PIECE)
                safe(UI.Layout)
            end, PIECE)
        end
    elseif ui.root then
        ui.root:Hide()
        ui.win.Hide()
    end
    return true
end

function UI.Initialize(settings, options)
    st.settings, st.pieces = settings, options.Pieces
    API.Listen(function() safe(UI.Layout) end)
    settings.Subscribe(function(keys)
        for _, key in ipairs(keys) do
            if key == "theme" or key == "themeAuto" or key == "textSize" or key == "interfaceScale" or key == "pieceAlpha"
                or key == "pieces" or key == "profile" or key == "reduceMotion" or key == "fairyDust" then
                safe(UI.Layout)
                return
            end
        end
    end)
    if not rawget(_G, "CreateFrame") or not rawget(_G, "C_CurrencyInfo") then return end
    local events = CreateFrame("Frame")
    for _, name in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED",
        "PLAYER_SPECIALIZATION_CHANGED", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA" }) do
        events:RegisterEvent(name)
    end
    events:SetScript("OnEvent", function(_, name, unit)
        if not ui.root or not ui.root:IsShown() then return end
        if name=="PLAYER_SPECIALIZATION_CHANGED" and unit~="player" then return end
        if name == "PLAYER_REGEN_DISABLED" then ui.root:EnableKeyboard(false)
        else
            if name == "PLAYER_REGEN_ENABLED" then
                ui.root:EnableKeyboard(true)
                ui.root:SetPropagateKeyboardInput(true)
            end
            safe(UI.Layout)
        end
    end)
end

function UI.UseFixture(data)
    if data then
        if not st.fixture then
            st.beforeFixture = { query = st.query, tab = st.tab, mode = st.mode, offset = st.offset, column = st.column }
        end
        st.query, st.tab, st.mode, st.offset, st.column = "", 1, 1, 0, 1
    elseif st.beforeFixture then
        for key, value in pairs(st.beforeFixture) do st[key] = value end
        st.beforeFixture = nil
    end
    st.fixture = data
    if ui.search then ui.search:SetText(st.query) end
end

function UI.Audit()
    local W=addon.Window
    local regions,seen={},{}
    local function shown(part)
        return part and (part.IsVisible and part:IsVisible() or not part.IsVisible and part:IsShown())
    end
    local function visible(part) return shown(part) and part:GetWidth()>0 end
    for _,entry in ipairs(st.regions or {}) do seen[entry.name]=visible(entry.part) end
    for _,name in ipairs(st.tab==1 and {"personagem","retrato","estatistica_1","estatistica_2","estatistica_3",
        "moedas","reputacao","ouro","variacao","historico","banco","total","projetos"} or
        {"resumo","total","banco","busca","personagens","registros"}) do
        regions[#regions+1]={name=name,visible=seen[name]==true}
    end
    for _,name in ipairs({"header","tabs"}) do
        local ok=true
        local pieces=ui.win.accountRegions[name] or {}
        for _,part in ipairs(pieces) do ok=ok and visible(part) end
        regions[#regions+1]={name=name,visible=ok and #pieces>0}
    end
    local flow=true
    for _,list in pairs(st.flow) do
        for i,span in ipairs(list) do
            if span.top<0 or span.bottom>st.geometry.height+.01 then flow=false end
            if i>1 then
                local gap=span.top-list[i-1].bottom
                flow=flow and gap>=-.01 and gap<=st.geometry.gap+.01
            end
        end
    end
    local points=#st.chartPoints
    local graph=points>=2 and #st.chartLines==points-1
    for _,point in ipairs(st.chartPoints) do graph=graph and visible(point) end
    for _,line in ipairs(st.chartLines) do graph=graph and shown(line) end
    local header=ui.win.accountRegions.header or {}
    local font=W.AccountFontAtLeast(ui.win,header[1],"winTitle") and W.AccountFontAtLeast(ui.win,header[2],"winSubtitle") and
        W.AccountFontAtLeast(ui.win,st.bodyFont,"winNav")
    return regions,flow,graph,font
end

function UI.Surface()
    if not ui.root then return {} end
    local parts = ui.win.Parts()
    return { root = ui.root, frame = parts.frame, window = parts, tab = st.tab, mode = st.mode,
        geometry = st.geometry, theme = st.theme and st.theme.key, data = st.data }
end

BINDING_NAME_NERDWOW_ECONOMY = "Personagens e economia"
function NerdWow_ToggleEconomy() return UI.Toggle() end
