local _,addon=...
local F,menus={},{}
addon.ActionFlyouts=F

-- GetActionInfo existe no ambiente restrito. As consultas dos integrantes
-- não existem lá. Só a composição fica pronta antes do combate.
F.click=[[
    local slot=(self:GetParent():GetAttribute("actionpage")-1)*12+self:GetID()
    local kind,id=GetActionInfo(slot)
    if kind=="flyout" and down~=control:GetAttribute("flyDown") then return false end
    local menu=kind=="flyout" and control:GetFrameRef("fly"..id)
    local same=menu and menu==opened and owner==self and menu:IsShown()
    if opened then opened:Hide() end
    opened,owner=nil,nil
    if kind=="flyout" then
        if menu and not same and menu:GetAttribute("available") then
            menu:ClearAllPoints()
            menu:SetPoint("BOTTOM",self,"TOP",0,4)
            menu:Show()
            opened,owner=menu,self
        end
        return false
    end
]]
local views,active={},nil
function F.IsOpen(view) return active==view end
function F.Attach(root,view)
    local button=view.frame
    views[button]=view
    if SecureHandlerWrapScript then SecureHandlerWrapScript(button,"OnClick",root,F.click) end
end
function F.Spells(id)
    local _,_,count,known=GetFlyoutInfo(id)
    local spells={}
    if known then
        for i=1,count do
            local spell,override,learned,name=GetFlyoutSlotInfo(id,i)
            local pet,petName
            if GetCallPetSpellInfo then pet,petName=GetCallPetSpellInfo(spell) end
            if learned and (not pet or petName and petName~="") then
                local last=spells[#spells]
                if last and name and name==last.name then spells[#spells]=nil end
                spells[#spells+1]={id=spell,icon=override and override>0 and override or spell,name=name}
            end
        end
    end
    return spells
end
local function create(menu,root)
    local b=CreateFrame("CheckButton",nil,menu,"SecureActionButtonTemplate")
    b:SetAttribute("type","spell")
    b:SetAttribute("useOnKeyDown",false)
    b:RegisterForClicks("AnyUp")
    SecureHandlerWrapScript(b,"OnClick",root,[[return button,true]],[[self:GetParent():Hide(); opened,owner=nil,nil]])
    b:HookScript("OnEnter",addon.Performance.Wrap("ActionFlyouts.OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetSpellByID(self:GetAttribute("spell"))
    end))
    b:HookScript("OnLeave",addon.Performance.Wrap("ActionFlyouts.OnLeave",function() GameTooltip:Hide() end))
    local view={frame=b}
    addon.ActionView.Button(view)
    return view
end
function F.Close()
    for _,entry in pairs(menus) do entry.frame:Hide(); entry.frame:SetAttribute("available",false) end
end
local flyoutSlots={}
function F.NeedsRefresh(slot)
    local kind,id=GetActionInfo(slot)
    local current=kind=="flyout" and id or nil
    return current~=flyoutSlots[slot]
end
function F.Refresh(root,side,theme,ts)
    if not GetFlyoutInfo or InCombatLockdown() then return end
    F.Close()
    root:SetAttribute("flyDown",GetCVarBool("ActionButtonUseKeyDown"))
    local seen={}
    for slot=1,180 do
        local kind,id=GetActionInfo(slot)
        flyoutSlots[slot]=kind=="flyout" and id or nil
        if kind=="flyout" and id and not seen[id] then
            seen[id]=true
            local spells=F.Spells(id)
            if not menus[id] then
                local menu=CreateFrame("Frame",nil,root,"SecureHandlerBaseTemplate")
                menu:Hide()
                menu:SetFrameStrata("DIALOG")
                -- A âncora é definida pelo pré-clique seguro. Os ganchos só
                -- atualizam texturas próprias, sem escrever no botão seguro.
                menu:HookScript("OnShow",addon.Performance.Wrap("ActionFlyouts.OnShow",function(self)
                    local _,anchor=self:GetPoint(1)
                    active=views[anchor]
                    if active then addon.ActionView.Arrow(active,true,true) end
                end))
                menu:HookScript("OnHide",addon.Performance.Wrap("ActionFlyouts.OnHide",function()
                    if active then addon.ActionView.Arrow(active,active.arrow:IsShown(),false) end
                    active=nil
                end))
                SecureHandlerSetFrameRef(root,"fly"..id,menu)
                menus[id]={frame=menu,buttons={}}
            end
            local entry=menus[id]
            local menu=entry.frame
            menu:SetSize(side,math.max(1,#spells)*(side+3))
            for i,spell in ipairs(spells) do
                local v=entry.buttons[i] or create(menu,root)
                entry.buttons[i]=v
                v.frame:SetAttribute("spell",spell.id)
                v.frame:ClearAllPoints()
                v.frame:SetPoint("BOTTOM",menu,"BOTTOM",0,(i-1)*(side+3))
                addon.ActionView.ButtonLayout(v,side,theme,ts)
                addon.ActionView.Paint(v,C_Spell.GetSpellTexture(spell.icon),"","")
                v.frame:Show()
            end
            for i=#spells+1,#entry.buttons do entry.buttons[i].frame:Hide() end
            menu:SetAttribute("available",#spells>0)
        end
    end
end
function F.Frames(out)
    for _,entry in pairs(menus) do
        out[#out+1]=entry.frame
        for _,b in ipairs(entry.buttons) do out[#out+1]=b.frame end
    end
end
