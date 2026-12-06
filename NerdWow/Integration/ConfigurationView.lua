local _,addon=...
local View={}
addon.ConfigurationView=View
local CIRCLE="Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
-- Livro de Configurações no visual do mockup (Identidade/interface.html, "Configurações do NerdWow"):
-- capa de couro com cantoneiras, índice em partes com numerais, pontilhado e página, capítulo com
-- grupos de opções, carimbo "Salvo" e rodapé com Modo de edição, Restaurar padrões e Voltar ao jogo.
-- Tinta e linhas do papel são tokens comuns aos seis temas (Temas.md); papel, couro, fita, selo e
-- metal seguem o tema resolvido a cada render.
local SHARED=addon.DialogueThemes.Resolve()
local UPPER={["á"]="Á",["à"]="À",["â"]="Â",["ã"]="Ã",["é"]="É",["ê"]="Ê",["í"]="Í",["ó"]="Ó",["ô"]="Ô",["õ"]="Õ",["ú"]="Ú",["ç"]="Ç"}
local function upper(text) return (text:upper():gsub("\195[\128-\191]",function(c) return UPPER[c] or c end)) end
local function rgb(hex) return tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255 end
local function paint(object,hex,alpha) local r,g,b=rgb(hex); object:SetColorTexture(r,g,b,alpha or 1) end
local function ink(object,hex,alpha) local r,g,b=rgb(hex); object:SetTextColor(r,g,b,alpha or 1) end
local function solid(parent,hex,alpha,layer)
    local t=parent:CreateTexture(nil,layer or "BACKGROUND"); paint(t,hex,alpha); return t
end
local function circle(parent,hex,alpha,layer)
    local t=parent:CreateTexture(nil,layer or "ARTWORK"); t:SetTexture(CIRCLE)
    local r,g,b=rgb(hex); t:SetVertexColor(r,g,b,alpha or 1); return t
end
local function label(parent)
    local l=parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    l:SetJustifyH("LEFT"); l:SetJustifyV("TOP"); l:SetWordWrap(true); l:SetNonSpaceWrap(true); return l
end
local function display(value)
    if value==nil then return addon.Text.unavailable end
    return tostring(value)
end
local function anchor(object,parent,x,y,width,height)
    object:ClearAllPoints(); object:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    if width then object:SetSize(width,height) end
end
function View.New(callbacks)
    local v={}
    -- Estado e frames em tabelas (limite de upvalues do Lua 5.1).
    local st={elapsed=0,pending=false,rendering=false,focus=nil,focusables={}}
    local ui={nav={},parts={},rows={},groups={},choices={}}
    local root=CreateFrame("Frame",nil,UIParent); root:Hide(); root:SetAllPoints(UIParent)
    root:SetFrameStrata("DIALOG"); root:EnableMouse(true); root:EnableKeyboard(false); root:SetPropagateKeyboardInput(true)
    ui.root=root
    ui.shade=solid(root,SHARED.night,.55); ui.shade:SetAllPoints()
    local cover=CreateFrame("Frame",nil,root); ui.cover=cover
    ui.shadows={}
    for i=1,4 do ui.shadows[i]=solid(cover,"000000",.09); ui.shadows[i]:SetPoint("CENTER",cover,"CENTER",0,-i*4) end
    ui.leather=solid(cover,"ffffff"); ui.leather:SetAllPoints()
    ui.edges={}; for i=1,4 do ui.edges[i]=solid(cover,SHARED.secondary,.35,"BORDER") end
    -- Cantoneiras de metal (cor secundária do tema), como as pontas do mockup.
    ui.corners={}; for i=1,8 do ui.corners[i]=solid(cover,SHARED.secondary,1,"ARTWORK") end
    local left=CreateFrame("Frame",nil,cover); local right=CreateFrame("Frame",nil,cover)
    ui.left,ui.right=left,right
    ui.paperLeft=solid(left,"ffffff"); ui.paperLeft:SetAllPoints()
    ui.paperRight=solid(right,"ffffff"); ui.paperRight:SetAllPoints()
    for _,page in ipairs({left,right}) do
        local t=page:CreateTexture(nil,"BACKGROUND")
        if type(C_Texture)=="table" and type(C_Texture.GetAtlasInfo)=="function" and C_Texture.GetAtlasInfo("QuestBG-Parchment") then
            t:SetAtlas("QuestBG-Parchment"); t:SetAllPoints(); t:SetAlpha(.23)
        end
    end
    ui.spineLeft,ui.spineRight=solid(left,"ffffff"),solid(right,"ffffff")
    local contents=CreateFrame("Frame",nil,cover); contents:SetAllPoints(); ui.contents=contents
    local ornaments=CreateFrame("Frame",nil,cover); ornaments:SetAllPoints(); ornaments:EnableMouse(false)
    ornaments:SetFrameLevel(contents:GetFrameLevel()+5)
    ui.ribbon=solid(ornaments,SHARED.seal,1,"OVERLAY"); ui.ribbonTips={}
    for i=1,30 do ui.ribbonTips[i]=solid(ornaments,SHARED.seal,1,"OVERLAY") end
    -- Cabeçalhos criados antes dos rótulos do índice (ordem de leitura das regiões).
    ui.brand,ui.brandNote=label(contents),label(contents)
    ui.emblem=contents:CreateTexture(nil,"ARTWORK"); ui.emblem:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    ui.emblemMask=contents:CreateMaskTexture(); ui.emblemMask:SetTexture(CIRCLE); ui.emblemMask:SetAllPoints(ui.emblem)
    ui.rules={solid(contents,SHARED.paperLine,.5),solid(contents,SHARED.paperLine,.5),solid(contents,SHARED.paperLine,.5)}
    ui.rules[3]:SetRotation(math.pi/4)
    ui.kicker,ui.title,ui.lead=label(contents),label(contents),label(contents)
    local indexScroll=CreateFrame("ScrollFrame",nil,contents); local indexChild=CreateFrame("Frame",nil,indexScroll)
    indexScroll:SetScrollChild(indexChild); indexScroll:EnableMouseWheel(true)
    indexChild:SetPoint("TOPLEFT",indexScroll,"TOPLEFT",0,0)
    ui.indexScroll,ui.indexChild=indexScroll,indexChild
    ui.indexNote=label(contents)
    local optionScroll=CreateFrame("ScrollFrame",nil,contents); local child=CreateFrame("Frame",nil,optionScroll)
    optionScroll:SetScrollChild(child); optionScroll:EnableMouseWheel(true); optionScroll:EnableMouse(true)
    child:SetPoint("TOPLEFT",optionScroll,"TOPLEFT",0,0)
    ui.optionScroll,ui.child=optionScroll,child
    ui.scrollTrack,ui.scrollThumb=solid(contents,SHARED.paperLine,.12),solid(contents,SHARED.paperLine,.5)
    local footer=CreateFrame("Frame",nil,contents); ui.footer=footer
    ui.footerRule=solid(footer,SHARED.paperLine,.22); ui.footerRule:SetPoint("TOPLEFT"); ui.footerRule:SetPoint("TOPRIGHT")
    ui.saved=label(footer)
    -- Carimbo "Salvo": lacre do selo que aparece por um instante depois de cada mudança.
    local stamp=CreateFrame("Frame",nil,contents); stamp:SetFrameLevel(contents:GetFrameLevel()+8); stamp:EnableMouse(false)
    stamp.disc,stamp.ring,stamp.inner=circle(stamp,SHARED.seal,1,"ARTWORK"),circle(stamp,SHARED.sealDark,1,"BORDER"),circle(stamp,SHARED.onSeal,.22,"OVERLAY")
    stamp.text=label(stamp); stamp.text:SetJustifyH("CENTER"); stamp.text:SetJustifyV("MIDDLE"); stamp.text:SetWordWrap(false)
    stamp:SetAlpha(0); ui.stamp=stamp
    local waiting=CreateFrame("Frame",nil,cover); waiting:SetAllPoints(); waiting:EnableMouse(true)
    waiting:SetFrameLevel(contents:GetFrameLevel()+40); waiting:Hide(); ui.waiting=waiting
    ui.loading=label(waiting); ui.loading:SetPoint("CENTER",cover,"CENTER",70,0)
    ui.loading:SetSize(340,40); ui.loading:SetJustifyH("CENTER"); ui.loading:SetText(addon.Text.configLoading)
    local menu=CreateFrame("Frame",nil,contents); menu:Hide(); menu:SetFrameLevel(contents:GetFrameLevel()+20); ui.menu=menu
    ui.menuFill=solid(menu,SHARED.paper); ui.menuFill:SetAllPoints()
    local confirm=CreateFrame("Frame",nil,cover); confirm:SetAllPoints(); confirm:Hide(); confirm:EnableMouse(true)
    confirm:SetFrameLevel(contents:GetFrameLevel()+30); ui.confirm=confirm
    ui.confirmShade=solid(confirm,SHARED.night,.65); ui.confirmShade:SetAllPoints()
    local confirmPaper=CreateFrame("Frame",nil,confirm); ui.confirmPaper=confirmPaper
    ui.confirmBase=solid(confirmPaper,SHARED.paper); ui.confirmBase:SetAllPoints()
    ui.confirmTitle,ui.confirmText=label(confirmPaper),label(confirmPaper)
    local function safe(fn,stage)
        return function(...)
            local ok,a,b=addon.DiagnosticAPI.Try(fn,...)
            if not ok then callbacks.Error(a,stage or "configuration_callback"); return end
            return a,b
        end
    end
    local function font(object,role,size,hex)
        local _,ready=addon.FontAPI.Apply(object,role,size)
        if not ready then error("font_pending",0) end
        if hex then ink(object,hex) end
        object:SetShadowOffset(0,0)
    end
    local function text(object,value,role,size,width)
        if value==nil or value=="" then object:SetText(""); object:Hide(); return 0 end
        font(object,role,size)
        object:SetSpacing(st.t.gap)
        object:SetWidth(width); object:SetHeight(100000); object:Show()
        object:SetText(addon.Conversation.LINE_SAMPLE)
        width=math.min(width,object:GetUnboundedStringWidth())
        object:SetWidth(width); object:SetHeight(100000); object:SetText(value or ""); object:Show()
        local height=object:GetStringHeight()
        if issecretvalue and issecretvalue(height) or type(height)~="number" or height<=0 or height>=math.huge then error("layout_unavailable") end
        object:SetHeight(height); return height
    end
    local function scrollbar()
        if not st.layout then return end
        local range=optionScroll:GetVerticalScrollRange(); local h=optionScroll:GetHeight()
        local thumb=math.max(20*st.layout.scale,h*h/(h+range))
        ui.scrollTrack:SetAlpha(range>1 and 1 or 0); ui.scrollThumb:SetAlpha(range>1 and 1 or 0)
        ui.scrollThumb:SetHeight(thumb)
        anchor(ui.scrollThumb,ui.scrollTrack,0,(range>0 and optionScroll:GetVerticalScroll()/range or 0)*(h-thumb))
    end
    local function wheel(frame,delta)
        frame:SetVerticalScroll(math.max(0,math.min(frame:GetVerticalScrollRange(),frame:GetVerticalScroll()-delta*38*st.layout.scale)))
        scrollbar()
    end
    indexScroll:SetScript("OnMouseWheel",safe(wheel)); optionScroll:SetScript("OnMouseWheel",safe(wheel))
    -- Realce de passagem do mouse e de foco (teclado ou clique), no tom do selo.
    local function feedback(frame,owner)
        if frame.feedback then return end
        local f={fill=solid(frame,SHARED.paperLine,0,"BORDER"),marker=solid(frame,SHARED.paperLine,0,"OVERLAY")}
        frame.feedback=f
        f.fill:SetPoint("TOPLEFT",frame,"TOPLEFT",0,0); f.fill:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",0,0)
        function frame.RefreshFeedback()
            if not st.layout or not st.theme then return end
            local active=f.hover or f.focus or f.childHover or f.childFocus
            local alpha=active and (f.selected and .32 or .24) or 0
            if frame.allowed==false then alpha=alpha*.45 end
            paint(f.fill,f.primary and st.theme.secondary or st.theme.seal,alpha)
            paint(f.marker,f.primary and SHARED.onSeal or st.theme.seal,active and .95 or 0)
            local x=-5*st.layout.scale
            if frame:GetObjectType()=="Frame" or f.selected~=nil then x=0 end
            f.marker:ClearAllPoints(); f.marker:SetPoint("TOPLEFT",frame,"TOPLEFT",x,0)
            f.marker:SetSize((f.selected and 5 or 3)*st.layout.scale,frame:GetHeight())
        end
        local function hook(event,callback)
            local previous=frame:GetScript(event)
            frame:SetScript(event,safe(function(...)
                if previous then previous(...) end
                callback()
            end,"configuration_feedback"))
        end
        local function update(field,value)
            f[field]=value; frame.RefreshFeedback()
            if owner then
                local key=field=="hover" and "childHover" or "childFocus"
                if value then owner.feedback[key]=frame
                elseif owner.feedback[key]==frame then owner.feedback[key]=nil end
                owner.RefreshFeedback()
            end
        end
        frame.SetKeyboardFocus=function(value) update("focus",value) end
        hook("OnEnter",function() update("hover",true) end)
        hook("OnLeave",function() update("hover",false) end)
        hook("OnHide",function() update("hover",false); update("focus",false) end)
        if frame:GetObjectType()=="EditBox" then
            hook("OnEditFocusGained",function() update("focus",true) end)
            hook("OnEditFocusLost",function() update("focus",false) end)
        else
            hook("OnMouseDown",function() update("focus",true) end)
            hook("OnMouseUp",function() update("focus",false) end)
        end
    end
    local function button(parent)
        local b=CreateFrame("Button",nil,parent); b:RegisterForClicks("LeftButtonUp")
        b.fill=solid(b,SHARED.paperLine,.07); b.fill:SetAllPoints()
        b.edges={}; for i=1,4 do b.edges[i]=solid(b,SHARED.paperLine,.5,"BORDER") end
        b.label=label(b); b.label:SetAllPoints(); b.label:SetJustifyH("CENTER"); b.label:SetJustifyV("MIDDLE"); b.label:SetWordWrap(false)
        return b
    end
    local function frameEdges(b,width,height,hex,alpha)
        local s=st.layout.scale
        for _,t in ipairs(b.edges) do paint(t,hex,alpha); t:ClearAllPoints(); t:Show() end
        b.edges[1]:SetPoint("TOPLEFT"); b.edges[1]:SetSize(width,s)
        b.edges[2]:SetPoint("BOTTOMLEFT"); b.edges[2]:SetSize(width,s)
        b.edges[3]:SetPoint("TOPLEFT"); b.edges[3]:SetSize(s,height)
        b.edges[4]:SetPoint("TOPRIGHT"); b.edges[4]:SetSize(s,height)
    end
    local function formatButton(b,caption,width,height,primary)
        local t=st.t
        b:SetSize(width,height); b.label:SetText(caption)
        font(b.label,"heading",t.heading,primary and SHARED.onSeal or SHARED.paperInk)
        width=math.max(width,b.label:GetUnboundedStringWidth()+16*t.unit)
        height=math.max(height,t.heading*1.6+8*t.unit)
        b:SetSize(width,height)
        paint(b.fill,st.theme.seal,primary and 1 or .04)
        frameEdges(b,width,height,st.theme.seal,.65)
        feedback(b); b.feedback.primary=primary; b.RefreshFeedback()
    end
    -- Carimbo "Salvo": aparece grande e assenta (escala 1,5 → 1), some depois de 1,4 s.
    local function showStamp()
        stamp.age=0; stamp:Show()
        stamp:SetScript("OnUpdate",function(self,delta)
            self.age=self.age+delta
            local inPart=math.min(1,self.age/.3)
            local out=self.age>1.4 and math.min(1,(self.age-1.4)/.3) or 0
            self:SetAlpha(inPart*(1-out)); self:SetScale(1.5-.5*(1-(1-inPart)^3))
            if out>=1 then self:SetScript("OnUpdate",nil); self:SetAlpha(0) end
        end)
    end
    v.Stamp=showStamp
    local function written(ok,code)
        if ok then showStamp() end
        return ok,code
    end
    local footerButtons={edit=button(footer),reset=button(footer),back=button(footer)}
    ui.footerButtons=footerButtons
    footerButtons.edit:SetScript("OnClick",safe(function() callbacks.EditMode() end))
    footerButtons.reset:SetScript("OnClick",safe(function() callbacks.Reset() end))
    footerButtons.back:SetScript("OnClick",safe(callbacks.Close))
    local accept,cancel=button(confirmPaper),button(confirmPaper)
    ui.accept,ui.cancel=accept,cancel
    accept:SetScript("OnClick",safe(function()
        local callback=st.confirmation; st.confirmation=nil; confirm:Hide()
        if callback then written(callback()) end
    end,"configuration_reset"))
    cancel:SetScript("OnClick",safe(function() st.confirmation=nil; confirm:Hide() end))
    local xClose=button(contents); xClose:SetScript("OnClick",safe(callbacks.Close)); ui.xClose=xClose
    local function row(index)
        local row=ui.rows[index]; if row then return row end
        row=CreateFrame("Frame",nil,child); row.title=label(row); row.description=label(row)
        row.rule=solid(row,SHARED.paperLine,.16); row.rule:SetPoint("BOTTOMLEFT"); row.rule:SetPoint("BOTTOMRIGHT")
        row.value=label(row); row.badge=label(row)
        row:EnableMouse(true); feedback(row)
        ui.rows[index]=row; return row
    end
    local controls={}
    controls.switch=function(row)
        local b=CreateFrame("Button",nil,row); b:RegisterForClicks("LeftButtonUp")
        b.track=solid(b,SHARED.paperLine,.2); b.ends={circle(b,SHARED.paperLine,.2),circle(b,SHARED.paperLine,.2)}
        b.wax=circle(b,SHARED.paper); b.rim=circle(b,SHARED.paperLine,.25); b.glow=circle(b,SHARED.onSeal,.28)
        b:SetScript("OnClick",safe(function() if row.spec.enabled then menu:Hide(); written(callbacks.Write(row.spec.id,not row.spec.value)) end end))
        return b
    end
    controls.slider=function(row)
        local f=CreateFrame("Slider",nil,row); f:SetOrientation("HORIZONTAL"); f:EnableMouse(true)
        f.track=solid(f,SHARED.paperLine,.3); f.fill=solid(f,SHARED.seal)
        f.thumb=solid(f,SHARED.secondary,1,"OVERLAY"); f.thumb:SetRotation(math.pi/4); f:SetThumbTexture(f.thumb)
        f.output=label(f)
        f:SetScript("OnValueChanged",safe(function(_,value)
            if st.rendering or not row.spec.enabled then return end
            local d=row.spec.definition; local step=d.step or 1
            value=math.max(d.min,math.min(d.max,d.min+math.floor((value-d.min)/step+.5)*step))
            written(callbacks.Write(row.spec.id,value))
        end))
        return f
    end
    -- Lista suspensa: escolhas que não cabem como seleção segmentada.
    local function openMenu(b,row)
        if not row.spec.enabled then return end
        local values=row.spec.definition.values
        local h=29*st.layout.scale
        menu:ClearAllPoints(); menu:SetPoint("TOPRIGHT",b,"BOTTOMRIGHT",0,-2*st.layout.scale)
        menu:SetSize(b:GetWidth(),#values*h); menu:Show()
        for i,choice in ipairs(values) do
            local item=ui.choices[i]
            if not item then item=button(menu); ui.choices[i]=item end
            item:Show(); anchor(item,menu,0,(i-1)*h)
            formatButton(item,choice.text,b:GetWidth(),h,false)
            local value,id=choice.value,row.spec.id
            item:SetScript("OnClick",safe(function() menu:Hide(); written(callbacks.Write(id,value)) end))
        end
        for i=#values+1,#ui.choices do ui.choices[i]:Hide() end
    end
    controls.select=function(row)
        local b=button(row)
        b.arrow=b:CreateTexture(nil,"OVERLAY"); b.arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
        b:SetScript("OnClick",safe(function() openMenu(b,row) end))
        return b
    end
    -- Seleção segmentada (c-seg do mockup): um botão por escolha, a escolhida no selo.
    controls.segments=function(row)
        local f=CreateFrame("Frame",nil,row); f.items={}
        f.fill=solid(f,SHARED.paperLine,.08); f.fill:SetAllPoints(); f.edges={}
        for i=1,4 do f.edges[i]=solid(f,SHARED.paperLine,.3,"BORDER") end
        return f
    end
    controls.text=function(row)
        local edit=CreateFrame("EditBox",nil,row)
        edit:SetAutoFocus(false); edit:SetMultiLine(false); edit:EnableMouse(true)
        edit.line=solid(edit,SHARED.paperLine,.5); edit.line:SetPoint("BOTTOMLEFT"); edit.line:SetPoint("BOTTOMRIGHT")
        edit:SetScript("OnEditFocusGained",function(self) menu:Hide(); self:HighlightText() end)
        edit:SetScript("OnEscapePressed",safe(callbacks.Close))
        edit:SetScript("OnEnterPressed",safe(function(self)
            -- Gravação ao confirmar (renomear perfil): só com Enter.
            if row.spec.commit and row.spec.enabled then written(callbacks.Write(row.spec.id,self:GetText())) end
            self:ClearFocus()
        end))
        edit:SetScript("OnTabPressed",safe(function(self) self:ClearFocus(); v.MoveFocus(IsShiftKeyDown and IsShiftKeyDown() and -1 or 1) end))
        edit:SetScript("OnTextChanged",safe(function(self,userInput)
            if st.rendering or not userInput then return end
            if row.spec.readOnly and not row.spec.writeKey or row.spec.soon then self:SetText(tostring(row.spec.value or "")); self:HighlightText(); return end
            if row.spec.commit then return end
            local ok=callbacks.Write(row.spec.id,self:GetText())
            if not ok then ui.saved:SetText(addon.Text.configInvalid) end
        end))
        return edit
    end
    controls.action=function(row)
        local b=button(row)
        b:SetScript("OnClick",safe(function() if row.spec.enabled then written(callbacks.Action(row.spec.id)) end end))
        return b
    end
    -- Cartão de perfil pronto: título e descrição dentro de um botão do tamanho da linha.
    controls.card=function(row)
        local b=CreateFrame("Button",nil,row); b:RegisterForClicks("LeftButtonUp")
        b.fill=solid(b,SHARED.paperLine,.06); b.fill:SetAllPoints(); b.edges={}
        for i=1,4 do b.edges[i]=solid(b,SHARED.paperLine,.22,"BORDER") end
        b.heading,b.note=label(b),label(b)
        b:SetScript("OnClick",safe(function() if row.spec.enabled then written(callbacks.Action(row.spec.id)) end end))
        return b
    end
    local function widgetKind(spec)
        if spec.kind=="action" and spec.style=="card" then return "card" end
        if spec.kind=="select" and spec.segmented then return "segments" end
        return spec.kind
    end
    local function control(row)
        row.widgets=row.widgets or {}
        local kind=widgetKind(row.spec)
        for key,widget in pairs(row.widgets) do if key~=kind then widget:Hide() end end
        if not controls[kind] then return end
        local w=row.widgets[kind]
        if not w then w=controls[kind](row); feedback(w,row); row.widgets[kind]=w end
        w:Show(); return w
    end
    -- Largura natural da seleção segmentada (para decidir entre ao lado, abaixo ou lista).
    local function segmentWidth(spec)
        local t,total=st.t,0
        local probe=ui.probe or label(contents); ui.probe=probe; probe:ClearAllPoints(); probe:SetPoint("TOPLEFT",contents,"TOPLEFT",0,0)
        font(probe,"body",t.body); probe:Show()
        for _,choice in ipairs(spec.definition.values or {}) do
            probe:SetText(choice.text); total=total+probe:GetUnboundedStringWidth()+22*t.unit
        end
        probe:SetText(""); probe:Hide()
        return total+4*st.layout.scale
    end
    -- Largura natural de um botão de ação (rótulo no papel "heading" mais as margens do formatButton).
    local function buttonWidth(caption)
        local t=st.t
        local probe=ui.probe or label(contents); ui.probe=probe; probe:ClearAllPoints(); probe:SetPoint("TOPLEFT",contents,"TOPLEFT",0,0)
        font(probe,"heading",t.heading); probe:Show(); probe:SetText(caption)
        local width=probe:GetUnboundedStringWidth()+16*t.unit
        probe:SetText(""); probe:Hide()
        return width
    end
    local function arrangeSegments(row,f,width,height)
        local spec,t,s=row.spec,st.t,st.layout.scale
        local values=spec.definition.values or {}
        f:SetSize(width,height)
        for _,edge in ipairs(f.edges) do paint(edge,SHARED.paperLine,.3) end
        frameEdges(f,width,height,SHARED.paperLine,.3)
        paint(f.fill,SHARED.paperLine,.08)
        local x=2*s
        for i,choice in ipairs(values) do
            local item=f.items[i]
            if not item then
                item=button(f); f.items[i]=item
                for _,edge in ipairs(item.edges) do edge:Hide() end
                local index=i
                item:SetScript("OnClick",safe(function()
                    local current=row.spec.definition.values[index]
                    if row.spec.enabled and current then written(callbacks.Write(row.spec.id,current.value)) end
                end))
                feedback(item,row)
            end
            item:Show()
            local chosen=choice.value==spec.value
            font(item.label,"body",t.body,chosen and SHARED.onSeal or SHARED.paperInkSoft)
            item.label:SetText(choice.text)
            local w=item.label:GetUnboundedStringWidth()+22*t.unit
            anchor(item,f,x,2*s,w,height-4*s)
            paint(item.fill,st.theme.seal,chosen and 1 or 0)
            for _,edge in ipairs(item.edges) do edge:Hide() end
            item:SetEnabled(spec.enabled); item.allowed=spec.enabled
            x=x+w
        end
        for i=#values+1,#f.items do f.items[i]:Hide() end
        f.allowed=spec.enabled; f:SetAlpha(spec.soon and .5 or 1)
    end
    local function arrangeControl(row,b,width,height)
        local spec,s=row.spec,st.t.unit
        local theme=st.theme
        b:SetSize(width,height)
        local enabled=spec.enabled or spec.kind=="text" and spec.readOnly and not spec.soon
        local kind=widgetKind(spec)
        if kind=="segments" then arrangeSegments(row,b,width,height); return end
        if spec.kind=="text" or spec.kind=="slider" then
            if enabled then b:Enable() else b:Disable() end
        else b:SetEnabled(enabled) end
        b.allowed=enabled; b:SetAlpha(spec.soon and .5 or 1)
        if kind=="card" then
            local t=st.t
            anchor(b.heading,b,12*s,10*s); local hh=text(b.heading,spec.title,"heading",t.heading,width-24*s)
            ink(b.heading,SHARED.paperInk)
            anchor(b.note,b,12*s,14*s+hh); local nh=text(b.note,spec.description or "","note",t.note,width-24*s)
            ink(b.note,SHARED.paperInkSoft)
            b:SetHeight(hh+nh+28*s)
            frameEdges(b,width,b:GetHeight(),SHARED.paperLine,.22)
            paint(b.fill,SHARED.paperLine,.06)
        elseif spec.kind=="switch" then
            b:SetSize(54*s,26*s)
            anchor(b.track,b,13*s,1*s,28*s,24*s)
            for i,t in ipairs(b.ends) do anchor(t,b,(i-1)*28*s,s,26*s,24*s) end
            local tr,tg,tb=rgb(addon.DialogueThemes.Mix(theme.paper,spec.value and theme.seal or SHARED.paperLine,.18))
            b.track:SetColorTexture(tr,tg,tb,1)
            for _,t in ipairs(b.ends) do t:SetVertexColor(tr,tg,tb,1) end
            anchor(b.rim,b,(spec.value and 30 or 2)*s,2*s,22*s,22*s)
            anchor(b.wax,b,(spec.value and 31 or 3)*s,3*s,20*s,20*s)
            local r,g,blue=rgb(spec.value and theme.seal or theme.paperDisabled); b.wax:SetVertexColor(r,g,blue,1)
            anchor(b.glow,b,(spec.value and 34 or 6)*s,5*s,9*s,6*s)
        elseif spec.kind=="slider" then
            local d=spec.definition
            b:SetWidth(width-60*s); b:SetMinMaxValues(d.min,d.max); b:SetValueStep(d.step or 1); b:SetObeyStepOnDrag(true)
            b:SetValue(spec.value)
            anchor(b.track,b,0,height/2,b:GetWidth(),2*s)
            anchor(b.fill,b,0,height/2,b:GetWidth()*(spec.value-d.min)/(d.max-d.min),2*s)
            paint(b.fill,theme.seal); paint(b.thumb,theme.secondary)
            b.thumb:SetSize(12*s,12*s)
            anchor(b.output,b,b:GetWidth()+10*s,4*s,50*s,math.max(22*s,st.t.heading*1.5))
            font(b.output,"number",st.t.heading,SHARED.paperInk); b.output:SetText(tostring(spec.value)..(spec.suffix or "")); b.output:SetJustifyH("RIGHT")
        elseif spec.kind=="select" then
            local caption=""
            for _,choice in ipairs(spec.definition.values or {}) do if choice.value==spec.value then caption=choice.text end end
            font(b.label,"body",st.t.body,SHARED.paperInk); b.label:SetText(caption)
            b.label:SetJustifyH("LEFT"); paint(b.fill,SHARED.paperLine,0)
            b.arrow:ClearAllPoints(); b.arrow:SetPoint("RIGHT",b,"RIGHT",0,0); b.arrow:SetSize(22*s,22*s)
            for _,edge in ipairs(b.edges) do edge:Hide() end
            b.edges[2]:Show(); b.edges[2]:ClearAllPoints(); b.edges[2]:SetPoint("BOTTOMLEFT"); b.edges[2]:SetSize(width,s)
        elseif spec.kind=="text" then
            font(b,"body",st.t.body,SHARED.paperInk); b:SetMaxLetters(spec.multiline and 4096 or spec.definition.maxLength or 512)
            b:SetMultiLine(spec.multiline==true)
            if not b:HasFocus() then b:SetText(tostring(spec.value or spec.placeholder or "")); b:SetCursorPosition(0) end
            b.line:SetHeight(s)
            if (spec.soon or spec.multiline) and (spec.value==nil or spec.value=="") and not b:HasFocus() then b:SetText(spec.placeholder or "") end
        elseif spec.kind=="action" then formatButton(b,spec.button or spec.title,width,height,spec.primary); b:SetAlpha(spec.enabled and 1 or .4) end
        b.RefreshFeedback()
    end
    local function dress()
        -- Couro da capa, páginas, lombada e cantoneiras pelo tema (re-tingidos a cada render).
        local theme=st.theme
        local function shade(object,orientation,a,aAlpha,b,bAlpha)
            local r1,g1,b1=rgb(a); local r2,g2,b2=rgb(b)
            object:SetGradient(orientation,CreateColor(r1,g1,b1,aAlpha),CreateColor(r2,g2,b2,bAlpha))
        end
        local mix=addon.DialogueThemes.Mix
        local spine=mix(theme.paperLine,"000000",.25)
        shade(ui.leather,"VERTICAL",theme.rodDark,1,mix(theme.rodDark,theme.rod,.45),1)
        shade(ui.paperRight,"VERTICAL",mix(theme.paper,theme.paperShade,.16),1,theme.paper,1)
        shade(ui.paperLeft,"VERTICAL",mix(theme.paper,theme.paperShade,.16),1,theme.paper,1)
        shade(ui.spineLeft,"HORIZONTAL",spine,0,spine,.34); shade(ui.spineRight,"HORIZONTAL",spine,.34,spine,0)
        for _,key in ipairs({"menuFill","confirmBase"}) do paint(ui[key],theme.paper) end
        for _,corner in ipairs(ui.corners) do paint(corner,theme.secondary,.95) end
        stamp.disc:SetVertexColor(rgb(theme.seal)); stamp.ring:SetVertexColor(rgb(theme.sealDark))
    end
    -- Índice (página esquerda): marca, filete, partes, capítulos com numeral, pontilhado e página.
    local function renderIndex()
        local t,s,L=st.t,st.layout.scale,st.layout
        local snapshot,theme=st.snapshot,st.theme
        local lw,h=L.left,L.height
        anchor(ui.emblem,contents,42*s,40*s,44*t.unit,44*t.unit)
        local round=true
        if addon.ThemeArt then addon.ThemeArt.Apply({ui.emblem},theme); round=theme.roundCrest==true end
        if round~=ui.masked then
            if round then ui.emblem:AddMaskTexture(ui.emblemMask) elseif ui.masked~=nil then ui.emblem:RemoveMaskTexture(ui.emblemMask) end
            ui.masked=round
        end
        local brandLeft=42*s+44*t.unit+12*t.unit
        anchor(ui.brand,contents,brandLeft,40*s)
        local brandHeight=text(ui.brand,addon.Text.configBrand,"title",t.title,lw-brandLeft-10*s); ink(ui.brand,SHARED.paperInk)
        anchor(ui.brandNote,contents,brandLeft,40*s+brandHeight+2*t.unit)
        local noteHeight=text(ui.brandNote,addon.Text.configBrandNote,"caption",t.caption,lw-brandLeft-10*s); ink(ui.brandNote,SHARED.paperInkSoft)
        local divider=40*s+math.max(44*t.unit,brandHeight+noteHeight+2*t.unit)+16*t.unit
        local ruleColor=addon.DialogueThemes.Mix(theme.seal,SHARED.paperInk,.45)
        anchor(ui.rules[1],contents,42*s,divider,(lw-70*s)/2-13*s,s)
        anchor(ui.rules[2],contents,42*s+(lw-70*s)/2+13*s,divider,(lw-70*s)/2-13*s,s)
        anchor(ui.rules[3],contents,42*s+(lw-70*s)/2-4*s,divider-4*s,8*s,8*s)
        for _,rule in ipairs(ui.rules) do paint(rule,ruleColor,.8) end
        anchor(ui.indexNote,contents,42*s,h-60*s)
        local indexHeight=text(ui.indexNote,addon.Text.configIndexFoot,"caption",t.caption,lw-60*s); ink(ui.indexNote,SHARED.paperInkSoft)
        local indexBottom=h-34*s-indexHeight
        anchor(ui.indexNote,contents,42*s,indexBottom)
        anchor(indexScroll,contents,34*s,divider+16*s,lw-40*s,indexBottom-divider-30*s); indexChild:SetWidth(lw-40*s)
        local y,partIndex=0,0
        local partColor=addon.DialogueThemes.Mix(theme.seal,SHARED.paperInk,.3)
        for index,spec in ipairs(snapshot.chapters) do
            if spec.part then
                partIndex=partIndex+1
                local part=ui.parts[partIndex]
                if not part then part=label(indexChild); ui.parts[partIndex]=part end
                y=y+(partIndex>1 and 10*s or 2*s)
                anchor(part,indexChild,9*s,y)
                y=y+text(part,upper(spec.part),"number",t.number,lw-60*s)+4*s; ink(part,partColor)
            end
            local b=ui.nav[index]
            if not b then
                b=CreateFrame("Button",nil,indexChild); b:RegisterForClicks("LeftButtonUp")
                b.fill=solid(b,SHARED.paperLine,.08); b.fill:SetAllPoints(); b.marker=solid(b,SHARED.seal)
                b.number,b.label,b.page=label(b),label(b),label(b); b.dots={}; ui.nav[index]=b
                feedback(b)
            end
            b:Show(); anchor(b,indexChild,0,y)
            anchor(b.number,b,9*s,9*s)
            font(b.number,"number",t.number)
            b.number:SetText(spec.roman)
            local numberWidth=math.max(30*t.unit,math.ceil(b.number:GetUnboundedStringWidth()+2*t.unit))
            local numberHeight=text(b.number,spec.roman,"number",t.number,numberWidth); ink(b.number,partColor)
            local pageText=spec.soon and addon.Text.configSoon or tostring(spec.page)
            local pageWidth=math.ceil((spec.soon and 62 or 26)*t.unit)
            local labelLeft=9*s+numberWidth+9*t.unit
            local labelWidth=lw-40*s-labelLeft-pageWidth-16*s
            anchor(b.label,b,labelLeft,6*s)
            local height=math.max(text(b.label,spec.title,"body",t.body,labelWidth),numberHeight+3*s); ink(b.label,SHARED.paperInk)
            local natural=b.label:GetUnboundedStringWidth()
            local dotCount=math.max(0,math.floor((labelWidth-natural-8*s)/(5*s)))
            for i=1,math.max(dotCount,#b.dots) do
                local dot=b.dots[i]
                if not dot then dot=solid(b,SHARED.paperLine,.35); b.dots[i]=dot end
                if i<=dotCount then dot:Show(); anchor(dot,b,labelLeft+natural+8*s+i*5*s,6*s+t.body*1.05,1.2*s,1.2*s) else dot:Hide() end
            end
            anchor(b.page,b,lw-40*s-pageWidth-8*s,8*s)
            height=math.max(height,text(b.page,pageText,spec.soon and "caption" or "number",spec.soon and t.caption or t.number,pageWidth))
            b.page:SetJustifyH("RIGHT"); ink(b.page,SHARED.paperInkSoft)
            b:SetSize(lw-40*s,height+13*s)
            b.fill:SetAlpha(spec.id==snapshot.chapter and 1 or 0); paint(b.fill,theme.seal,.12)
            b.marker:SetAlpha(spec.id==snapshot.chapter and 1 or 0); paint(b.marker,theme.seal)
            anchor(b.marker,b,0,0,3*s,b:GetHeight())
            b.feedback.selected=spec.id==snapshot.chapter
            b.RefreshFeedback()
            local id=spec.id; b:SetScript("OnClick",safe(function()
                for _,item in ipairs(ui.nav) do item.feedback.focus=false end
                menu:Hide(); optionScroll:SetVerticalScroll(0); st.focus=nil; callbacks.Select(id)
            end))
            y=y+b:GetHeight()+2*s
        end
        for index=partIndex+1,#ui.parts do ui.parts[index]:Hide() end
        for index=#snapshot.chapters+1,#ui.nav do ui.nav[index]:Hide() end
        indexChild:SetHeight(y); indexScroll:UpdateScrollChildRect()
    end
    -- Título de grupo da página: nome no tom do selo e filete que se apaga para a direita.
    local function groupHeading(index,caption,y,width)
        local t,s=st.t,st.layout.scale
        local g=ui.groups[index]
        if not g then g={label=label(child),line=solid(child,SHARED.paperLine,.5)}; ui.groups[index]=g end
        anchor(g.label,child,0,y)
        local h=text(g.label,caption,"heading",t.heading,width*.7)
        local tone=addon.DialogueThemes.Mix(st.theme.seal,SHARED.paperInk,.3)
        ink(g.label,tone)
        local textWidth=g.label:GetUnboundedStringWidth()
        local r,gg,b=rgb(st.theme.seal)
        g.line:Show(); anchor(g.line,child,math.min(width*.7,textWidth)+10*s,y+h/2,math.max(1,width-textWidth-10*s),s)
        g.line:SetGradient("HORIZONTAL",CreateColor(r,gg,b,.45),CreateColor(r,gg,b,0))
        return h
    end
    -- Página do capítulo: kicker, título, frase de abertura e as opções em grupos.
    local function renderPage()
        local t,s,L=st.t,st.layout.scale,st.layout
        local snapshot=st.snapshot
        local lw,rw,h=L.left,L.right,L.height
        local x=14*s+lw+34*s; local width=rw-68*s
        local header=snapshot.header
        anchor(ui.kicker,contents,x,40*s)
        local kh=text(ui.kicker,string.format(addon.Text.configChapter,header.roman or "")..(header.soon and " · "..addon.Text.configSoon or ""),"caption",t.caption,width-90*s)
        ink(ui.kicker,addon.DialogueThemes.Mix(st.theme.seal,SHARED.paperInk,.25))
        local titleTop=40*s+kh+5*t.unit
        anchor(ui.title,contents,x,titleTop); local th=text(ui.title,header.title,"title",t.title,width-90*s); ink(ui.title,SHARED.paperInk)
        anchor(ui.lead,contents,x,titleTop+th+4*t.unit); local lh=text(ui.lead,header.description,"body",t.body,width-90*s); ink(ui.lead,SHARED.paperInkSoft)
        -- Carimbo no canto da página, girado como no mockup.
        local size=62*t.unit
        stamp:SetSize(size,size); stamp:ClearAllPoints(); stamp:SetPoint("CENTER",contents,"TOPLEFT",x+width-size/2,-(34*s+size/2))
        stamp.ring:SetAllPoints(); stamp.disc:ClearAllPoints(); stamp.disc:SetPoint("CENTER"); stamp.disc:SetSize(size*.86,size*.86)
        stamp.inner:ClearAllPoints(); stamp.inner:SetPoint("CENTER",stamp,"CENTER",-size*.12,size*.14); stamp.inner:SetSize(size*.34,size*.26)
        font(stamp.text,"number",t.number,SHARED.onSeal); stamp.text:SetText(addon.Text.configStamp); stamp.text:SetAllPoints()
        local top=titleTop+th+lh+16*t.unit
        anchor(optionScroll,contents,x,top,width,h-top-78*s); child:SetWidth(width)
        anchor(ui.scrollTrack,contents,x+width+10*s,top,2*s,optionScroll:GetHeight()); ui.scrollThumb:SetWidth(2*s)
        st.focusables={}
        local y,index,groupIndex,group=4*s,1,0,nil
        local options=snapshot.options
        while index<=#options do
            local spec=options[index]
            if spec.group and spec.group~=group then
                group=spec.group; groupIndex=groupIndex+1
                y=y+(groupIndex>1 and 14*s or 2*s)
                y=y+groupHeading(groupIndex,spec.group,y,width)+6*s
            end
            if spec.kind=="indicator" or spec.style=="card" then
                -- Cartões lado a lado: indicadores em até três colunas, perfis prontos em duas.
                local card=spec.style=="card"
                local limit=card and 2 or 3
                local count=1
                while count<limit and options[index+count] and options[index+count].group==spec.group
                    and (card and options[index+count].style=="card" or not card and options[index+count].kind=="indicator") do count=count+1 end
                local cardWidth=(width-(limit-1)*10*s)/limit; if not card then cardWidth=(width-(count-1)*10*s)/count end
                local maxHeight=0
                for column=1,count do
                    local row=row(index+column-1); row.spec=options[index+column-1]; row:Show()
                    row.badge:Hide(); row.description:Hide(); row.rule:Hide(); row.title:Hide(); row.value:Hide()
                    anchor(row,child,(column-1)*(cardWidth+10*s),y)
                    if card then
                        if row.card then row.card:Hide() end
                        local b=control(row)
                        anchor(b,row,0,0); arrangeControl(row,b,cardWidth,40*s)
                        row:SetSize(cardWidth,b:GetHeight()); maxHeight=math.max(maxHeight,b:GetHeight())
                        st.focusables[#st.focusables+1]={widget=b,row=row}
                    else
                        if row.widgets then for _,w in pairs(row.widgets) do w:Hide() end end
                        row.card=row.card or solid(row,SHARED.paperLine,.06); row.card:SetAllPoints(); row.card:Show()
                        anchor(row.value,row,10*s,10*s)
                        local vh=text(row.value,display(row.spec.value),"heading",t.heading,cardWidth-20*s); ink(row.value,SHARED.paperInk)
                        anchor(row.title,row,10*s,14*s+vh)
                        local hh=text(row.title,row.spec.title,"note",t.note,cardWidth-20*s); ink(row.title,SHARED.paperInkSoft)
                        maxHeight=math.max(maxHeight,vh+hh+25*s); row:SetSize(cardWidth,vh+hh+25*s)
                    end
                end
                for column=1,count do
                    local item=ui.rows[index+column-1]; item:SetHeight(maxHeight)
                    if card then local b=item.widgets.card; b:SetHeight(maxHeight); frameEdges(b,cardWidth,maxHeight,SHARED.paperLine,.22) end
                    item.RefreshFeedback()
                end
                y=y+maxHeight+10*s; index=index+count
            else
                local row=row(index); row.spec=spec; row:Show(); anchor(row,child,0,y)
                if row.card then row.card:Hide() end
                local nextSpec=options[index+1]
                local last=not nextSpec or nextSpec.group~=spec.group
                row.rule:SetAlpha(last and 0 or 1); row.rule:Show(); row.rule:SetHeight(s); row.value:Hide(); row.badge:Hide()
                -- Seleção segmentada quando as escolhas cabem; senão, lista suspensa.
                spec.segmented=nil
                local below=false
                if spec.kind=="select" and spec.definition and spec.definition.values and #spec.definition.values<=6 then
                    local natural=segmentWidth(spec)
                    if natural<=width*.48 then spec.segmented=true
                    elseif natural<=width-14*s then spec.segmented=true; below=true end
                end
                local controlWidth=spec.kind=="switch" and 54*t.unit or spec.kind=="action" and 170*s or 230*s
                if spec.segmented and not below then controlWidth=segmentWidth(spec) end
                if spec.kind=="action" then
                    local natural=buttonWidth(spec.button or spec.title)
                    if natural>width*.5 then below=true; controlWidth=natural else controlWidth=math.max(controlWidth,natural) end
                end
                local b=control(row)
                local full=spec.fullWidth or below or spec.kind=="info" and not spec.description
                local titleWidth=full and width or width-controlWidth-24*s
                anchor(row.title,row,7*s,12*s)
                local hh=text(row.title,spec.title..(spec.soon and " · "..addon.Text.configSoon or ""),"body",t.body,titleWidth-7*s)
                ink(row.title,SHARED.paperInk,spec.soon and .55 or 1)
                anchor(row.description,row,7*s,16*s+hh)
                local dh=text(row.description,spec.description or "","note",t.note,titleWidth-7*s)
                ink(row.description,SHARED.paperInkSoft,spec.soon and .55 or 1)
                local height=hh+(spec.description and dh+4*s or 0)+24*s
                if spec.kind=="info" then
                    anchor(row.value,row,full and 0 or width-controlWidth,full and height-8*s or 12*s)
                    local vh=text(row.value,display(spec.value),"body",t.body,full and width or controlWidth)
                    ink(row.value,SHARED.paperInkSoft); height=full and height+vh+5*s or math.max(height,vh+24*s)
                elseif b then
                    local controlHeight=spec.multiline and t.body*1.45*4+12*s or spec.segmented and math.max(30*s,t.body*1.5+8*s) or 30*s
                    local by=full and height-8*s or math.max(12*s,(height-controlHeight)/2)
                    -- Botão de ação abaixo do título mantém a largura natural (não ocupa a linha inteira).
                    local controlLeft=full and 0 or width-controlWidth
                    local actionBelow=below and spec.kind=="action"
                    if actionBelow then controlLeft=7*s end
                    anchor(b,row,controlLeft,by)
                    arrangeControl(row,b,full and not actionBelow and width or controlWidth,controlHeight)
                    height=math.max(height,by+b:GetHeight()+12*s)
                    if spec.kind~="text" or spec.enabled then st.focusables[#st.focusables+1]={widget=b,row=row} end
                end
                row:SetSize(width,height); row.RefreshFeedback(); y=y+height; index=index+1
            end
        end
        for i=#options+1,#ui.rows do ui.rows[i]:Hide() end
        for i=groupIndex+1,#ui.groups do ui.groups[i].label:Hide(); ui.groups[i].line:Hide() end
        child:SetHeight(y+10*s); optionScroll:UpdateScrollChildRect()
        optionScroll:SetVerticalScroll(math.min(optionScroll:GetVerticalScroll(),optionScroll:GetVerticalScrollRange())); scrollbar()
        return top
    end
    -- Rodapé: aviso de salvamento e os três botões do mockup (cabem na linha ou descem sob o aviso).
    local function renderFooter(top)
        local t,s,L=st.t,st.layout.scale,st.layout
        local lw,rw,h,w=L.left,L.right,L.height,L.width
        local buttons=footerButtons
        formatButton(buttons.back,addon.Text.configBack,74*s,33*s,true)
        formatButton(buttons.reset,addon.Text.configReset,120*s,33*s,false)
        formatButton(buttons.edit,addon.Text.configEdit,120*s,33*s,false)
        local gap=8*t.unit
        local actions=buttons.edit:GetWidth()+buttons.reset:GetWidth()+buttons.back:GetWidth()+2*gap
        local inner=rw-68*s
        local noteRoom=inner-actions-18*s
        local stacked=noteRoom<t.body*7
        local noteWidth=stacked and inner or noteRoom
        anchor(footer,contents,14*s+lw,h-70*s,rw,56*s); anchor(ui.saved,footer,34*s,12*s)
        local savedHeight=text(ui.saved,addon.Text.configSaved,"caption",t.caption,noteWidth); ink(ui.saved,SHARED.paperInkSoft)
        local buttonHeight=buttons.back:GetHeight()
        local footerHeight=stacked and savedHeight+buttonHeight+34*s or math.max(56*s,buttonHeight+28*s,savedHeight+20*s)
        anchor(footer,contents,14*s+lw,h-14*s-footerHeight,rw,footerHeight); ui.footerRule:SetHeight(s)
        anchor(ui.saved,footer,34*s,stacked and 12*s or (footerHeight-savedHeight)/2)
        local by=stacked and footerHeight-buttonHeight-12*s or (footerHeight-buttonHeight)/2
        local bx=rw-34*s-actions
        anchor(buttons.edit,footer,bx,by); bx=bx+buttons.edit:GetWidth()+gap
        anchor(buttons.reset,footer,bx,by); bx=bx+buttons.reset:GetWidth()+gap
        anchor(buttons.back,footer,bx,by)
        optionScroll:SetHeight(h-top-footerHeight-22*s); optionScroll:UpdateScrollChildRect()
        ui.scrollTrack:SetHeight(optionScroll:GetHeight()); scrollbar()
        formatButton(xClose,"×",28*s,28*s,false); anchor(xClose,contents,w-42*s,22*s)
        font(xClose.label,"heading",t.heading,SHARED.paperInkSoft)
        for _,edge in ipairs(xClose.edges) do edge:Hide() end; xClose.fill:SetAlpha(0)
    end
    local function renderConfirm()
        local t,s=st.t,st.layout.scale
        local kind=st.confirmKind
        confirm:Show(); confirm:SetAlpha(0) -- shown at alpha zero so native metrics exist.
        confirmPaper:SetSize(480*s,210*s); confirmPaper:ClearAllPoints(); confirmPaper:SetPoint("CENTER",cover,"CENTER",0,0)
        anchor(ui.confirmTitle,confirmPaper,26*s,22*s)
        local title=kind and addon.Text.configConfirmTitles[kind] or addon.Text.configResetTitle
        local body=kind and addon.Text.configConfirmTexts[kind] or addon.Text.configResetText
        local th=text(ui.confirmTitle,title,"title",t.title,428*s); ink(ui.confirmTitle,SHARED.paperInk)
        anchor(ui.confirmText,confirmPaper,26*s,30*s+th)
        local bh=text(ui.confirmText,body,"body",t.body,428*s); ink(ui.confirmText,SHARED.paperInkSoft)
        formatButton(accept,kind and addon.Text.configConfirmAccept[kind] or addon.Text.configAccept,150*s,34*s,true)
        formatButton(cancel,addon.Text.configCancel,130*s,34*s,false)
        local by=math.max(150*s,44*s+th+bh)
        anchor(accept,confirmPaper,26*s,by); anchor(cancel,confirmPaper,26*s+accept:GetWidth()+14*s,by)
        confirmPaper:SetHeight(by+accept:GetHeight()+26*s)
        confirm:SetAlpha(1); if not st.confirmation then confirm:Hide() end
    end
    local function render()
        local dimensions=addon.DiagnosticAPI.Dimensions(UIParent,root)
        st.layout=assert(addon.ConfigurationBook.Layout(dimensions.viewportWidth,dimensions.viewportHeight),"layout_unavailable")
        st.t=addon.FontAPI.Scale(st.snapshot.textSize)
        local s,L=st.layout.scale,st.layout
        local w,h,lw,rw=L.width,L.height,L.left,L.right
        -- Uma sondagem de prontidão por face da Noto Sans serve a todos os tamanhos.
        for _,role in ipairs(addon.FontAPI.Roles()) do addon.FontAPI.Prepare(role,st.t.body) end
        dress()
        cover:SetSize(w,h)
        for i,t in ipairs(ui.shadows) do t:SetSize(w+i*7*s,h+i*7*s) end
        anchor(left,cover,14*s,14*s,lw,h-28*s); anchor(right,cover,14*s+lw,14*s,rw,h-28*s)
        for _,t in ipairs(ui.edges) do t:ClearAllPoints(); paint(t,st.theme.secondary,.4) end
        local edges=ui.edges
        edges[1]:SetPoint("TOPLEFT",cover,"TOPLEFT",3*s,-3*s); edges[1]:SetSize(w-6*s,s)
        edges[2]:SetPoint("BOTTOMLEFT",cover,"BOTTOMLEFT",3*s,3*s); edges[2]:SetSize(w-6*s,s)
        edges[3]:SetPoint("TOPLEFT",cover,"TOPLEFT",3*s,-3*s); edges[3]:SetSize(s,h-6*s)
        edges[4]:SetPoint("TOPRIGHT",cover,"TOPRIGHT",-3*s,-3*s); edges[4]:SetSize(s,h-6*s)
        -- Cantoneiras em L nos quatro cantos da capa.
        local arm,thick=30*s,4*s
        for i,point in ipairs({"TOPLEFT","TOPRIGHT","BOTTOMLEFT","BOTTOMRIGHT"}) do
            local a,b=ui.corners[i*2-1],ui.corners[i*2]
            a:ClearAllPoints(); a:SetPoint(point,cover,point,0,0); a:SetSize(arm,thick)
            b:ClearAllPoints(); b:SetPoint(point,cover,point,0,0); b:SetSize(thick,arm)
        end
        anchor(ui.spineLeft,left,lw-20*s,0,20*s,h-28*s); anchor(ui.spineRight,right,0,0,22*s,h-28*s)
        anchor(ui.ribbon,cover,14*s+lw-11*s,-6*s,22*s,77*s); paint(ui.ribbon,st.theme.seal)
        for i=1,15 do
            local width=11*(1-(i-1)/15)*s
            anchor(ui.ribbonTips[i*2-1],cover,14*s+lw-11*s,(70+i)*s,width,s)
            anchor(ui.ribbonTips[i*2],cover,14*s+lw+11*s-width,(70+i)*s,width,s)
            paint(ui.ribbonTips[i*2-1],st.theme.seal); paint(ui.ribbonTips[i*2],st.theme.seal)
        end
        renderIndex()
        local top=renderPage()
        renderFooter(top)
        renderConfirm()
        -- Código recém-exportado: o campo recebe foco com o texto selecionado para Ctrl+C.
        if st.snapshot.selectCode then
            for _,item in ipairs(ui.rows) do
                if item:IsShown() and item.spec and item.spec.id=="code" and item.widgets and item.widgets.text then
                    item.widgets.text:SetFocus(); item.widgets.text:HighlightText()
                end
            end
        end
    end
    local function animate(_,delta)
        st.elapsed=math.min(.7,st.elapsed+delta)
        local p=1-(1-st.elapsed/.7)^3
        cover:SetAlpha(p); cover:SetScale(.98+.02*p)
        cover:ClearAllPoints(); cover:SetPoint("CENTER",root,"CENTER",0,-14*st.layout.scale*(1-p))
        if st.elapsed==.7 then root:SetScript("OnUpdate",nil) end
    end
    -- Foco por teclado (Tab): percorre os controles da página; setas mudam o controle em foco.
    local function focused() return st.focus and st.focusables[st.focus] end
    local function setFocus(index)
        local current=focused()
        if current and current.widget.SetKeyboardFocus then current.widget.SetKeyboardFocus(false) end
        st.focus=index
        local item=focused()
        if not item then return end
        if item.widget:GetObjectType()=="EditBox" then item.widget:SetFocus()
        elseif item.widget.SetKeyboardFocus then item.widget.SetKeyboardFocus(true) end
    end
    function v.MoveFocus(delta)
        local count=#st.focusables
        if count==0 then return end
        local index=st.focus and (st.focus-1+delta)%count+1 or (delta>0 and 1 or count)
        setFocus(index)
    end
    local function adjust(delta)
        local item=focused(); if not item then return false end
        local spec=item.row.spec
        if not spec.enabled then return true end
        if spec.kind=="slider" then
            local d=spec.definition; local step=d.step or 1
            local value=math.max(d.min,math.min(d.max,spec.value+delta*step))
            if value~=spec.value then written(callbacks.Write(spec.id,value)) end
        elseif spec.kind=="select" then
            local values=spec.definition.values or {}
            for i,choice in ipairs(values) do
                if choice.value==spec.value then
                    local target=values[math.max(1,math.min(#values,i+delta))]
                    if target and target.value~=spec.value then written(callbacks.Write(spec.id,target.value)) end
                    break
                end
            end
        elseif spec.kind=="switch" then
            if (delta>0)~=(spec.value==true) then written(callbacks.Write(spec.id,delta>0)) end
        end
        return true
    end
    local function activate()
        local item=focused(); if not item then return false end
        local spec=item.row.spec
        if not spec.enabled then return true end
        if spec.kind=="switch" then written(callbacks.Write(spec.id,not spec.value))
        elseif spec.kind=="action" then written(callbacks.Action(spec.id))
        elseif spec.kind=="select" and not spec.segmented then openMenu(item.widget,item.row) end
        return true
    end
    function v.IsOpen() return root:IsShown() end
    function v.Open()
        if not root:IsShown() then st.elapsed=0; st.focus=nil end
        root:Show(); root:EnableKeyboard(true); root:SetPropagateKeyboardInput(true)
    end
    function v.Hide()
        for _,row in ipairs(ui.rows) do if row.widgets and row.widgets.text then row.widgets.text:ClearFocus() end end
        st.pending=false; root:SetScript("OnUpdate",nil); root:EnableKeyboard(false); root:SetPropagateKeyboardInput(true)
        root:Hide(); menu:Hide(); st.confirmation=nil; confirm:Hide()
    end
    function v.Render(input,newTheme)
        local keep=st.snapshot and input and st.snapshot.chapter==input.chapter
        st.snapshot,st.theme=input,newTheme; st.rendering=true
        if not keep then st.focus=nil end
        contents:SetAlpha(0); ui.waiting:Hide(); ui.loading:Hide()
        local ok,fault=addon.DiagnosticAPI.Try(render)
        st.rendering=false
        if not ok then
            if fault.message~="font_pending" then addon.DiagnosticAPI.Raise(fault,"configuration_error") end
            st.pending=true; ui.waiting:Show(); ui.loading:Show(); ink(ui.loading,SHARED.paperInkSoft)
            if not st.confirmation then confirm:Hide() end
        else
            st.pending=false; contents:SetAlpha(1)
            if st.focus and st.focus>#st.focusables then st.focus=nil end
            local item=focused()
            if item and item.widget.SetKeyboardFocus and item.widget:GetObjectType()~="EditBox" then item.widget.SetKeyboardFocus(true) end
        end
        if st.layout then animate(nil,0); if st.elapsed<.7 then root:SetScript("OnUpdate",safe(animate)) end end
        return not st.pending
    end
    -- kind (opcional): confirmação de ação (configConfirmTitles); sem ele, Restaurar padrões.
    function v.Confirm(callback,kind)
        for _,row in ipairs(ui.rows) do if row.widgets and row.widgets.text then row.widgets.text:ClearFocus() end end
        st.confirmation,st.confirmKind=callback,kind; menu:Hide()
        if st.layout and st.t then safe(renderConfirm,"configuration_confirm")() end
        confirm:Show()
    end
    root:SetScript("OnKeyDown",safe(function(_,key)
        root:SetPropagateKeyboardInput(true)
        local typing=GetCurrentKeyBoardFocus()
        if key=="ESCAPE" then
            if confirm:IsShown() then st.confirmation=nil; confirm:Hide()
            elseif menu:IsShown() then menu:Hide() else callbacks.Close() end
            root:SetPropagateKeyboardInput(false)
        elseif typing or confirm:IsShown() then return
        elseif key=="TAB" then
            menu:Hide(); v.MoveFocus(IsShiftKeyDown and IsShiftKeyDown() and -1 or 1); root:SetPropagateKeyboardInput(false)
        elseif (key=="LEFT" or key=="RIGHT") and focused() then
            adjust(key=="LEFT" and -1 or 1); root:SetPropagateKeyboardInput(false)
        elseif (key=="ENTER" or key=="SPACE") and focused() then
            activate(); root:SetPropagateKeyboardInput(false)
        elseif (key=="UP" or key=="DOWN") and focused() then
            v.MoveFocus(key=="UP" and -1 or 1); root:SetPropagateKeyboardInput(false)
        elseif key=="UP" or key=="DOWN" then
            menu:Hide(); optionScroll:SetVerticalScroll(0); callbacks.Move(key=="UP" and -1 or 1); root:SetPropagateKeyboardInput(false)
            for _,b in ipairs(ui.nav) do b.feedback.focus=b.feedback.selected; b.RefreshFeedback() end
        end
    end))
    root:SetScript("OnKeyUp",function() root:SetPropagateKeyboardInput(true) end)
    root:SetScript("OnMouseDown",function() menu:Hide() end)
    function v.Surface() return root end
    -- Inspeção (autoteste e geometria): capa, rodapé e carimbo.
    function v.Parts() return {root=root,cover=cover,footer=footer,stamp=stamp,index=indexScroll,page=optionScroll} end
    root:SetScript("OnHide",function()
        root:SetScript("OnUpdate",nil); root:EnableKeyboard(false)
        if addon.SelfTestAPI then addon.SelfTestAPI.InterfaceClosed() end
    end)
    root:SetScript("OnSizeChanged",safe(function() if root:IsShown() and not st.rendering then callbacks.Ready() end end))
    addon.FontAPI.Watch(safe(function() if root:IsShown() and not st.rendering then callbacks.Ready() end end,"configuration_fonts"),"configuration")
    return v
end
