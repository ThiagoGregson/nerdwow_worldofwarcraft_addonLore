local _,addon=...
local F={list={}}
addon.UnitFrame=F
local waitingForProfile=false
function F.WaitForProfile() waitingForProfile=true end
function F.ProfileReady()
    if not waitingForProfile then return end
    waitingForProfile=false
    for _,ui in ipairs(F.list) do ui.Layout() end
end

-- Controle comum das janelas do jogador e do alvo: quadro seguro, espera pelo fim do combate, lugar ao lado das barras,
-- troca com o quadro do jogo e exemplos do autoteste. spec descreve o que muda entre elas; c é o estado visível a ela.
local base={"PLAYER_ENTERING_WORLD","PLAYER_REGEN_ENABLED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED","ZONE_CHANGED_NEW_AREA",
    "EDIT_MODE_LAYOUTS_UPDATED"}
local observed={textSize=true,interfaceScale=true,theme=true,themeAuto=true,profile=true,actionRows=true}

function F.New(spec)
    local UI,c={},{}
    F.list[#F.list+1]=UI
    local native,code,option=spec.native,spec.code,spec.option
    local modeNotice
    local listener,settings,entered,ready,pending,restoreLayer,simulatedCombat,blockKey
    local testing,visible,failed,choice

    function c.Guard(stage,fn)
        local ok,fault=addon.DiagnosticAPI.Try(fn,c)
        c.failed=c.failed or {}
        if ok then c.failed[stage]=nil
        elseif not c.failed[stage] then
            c.failed[stage]=true
            addon.DiagnosticAPI.Record("interface",code.."_frame_failed",fault,{stage=stage})
        end
    end
    local function refresh()
        if c.fixture then c.Guard("sample",spec.sample) else spec.refresh(c) end
    end
    local function enter(self)
        if addon.CenterFade then addon.CenterFade.Hover(true) end
        local unit=not c.fixture and spec.tooltip(c)
        if not unit then return end
        GameTooltip_SetDefaultAnchor(GameTooltip,self)
        GameTooltip:SetUnit(unit)
    end
    local function leave()
        if addon.CenterFade then addon.CenterFade.Hover(false) end
        GameTooltip:Hide()
    end
    local function build()
        -- Um único quadro protegido. Alvo e menu de contexto são os do modelo da Blizzard, por atributos.
        local root=CreateFrame("Button",spec.name,UIParent,"SecureUnitButtonTemplate")
        root:Hide()
        root:SetFrameStrata("LOW")
        for name,value in pairs(spec.attributes) do root:SetAttribute(name,value) end
        root:SetAttribute("*type1","target")
        root:SetAttribute("*type2","togglemenu")
        root:RegisterForClicks("AnyUp")
        root:HookScript("OnEnter",addon.Performance.Wrap(spec.label..".OnEnter",enter))
        root:HookScript("OnLeave",addon.Performance.Wrap(spec.label..".OnLeave",leave))
        c.view=spec.create(root)
        c.root=root
    end

    local function block()
        local bars=addon.ActionBarsUI
        local current=bars and bars.Block()
        if current then return current,true end
        return addon.ActionView.Block(tonumber(settings.Read("actionRows")),settings,addon.StatusBarsUI and addon.StatusBarsUI.Dock()),false
    end
    local function keyOf(b,joined)
        return table.concat({b.side,b.left,b.top,b.width,b.height,tostring(joined)},"|")
    end
    local function measure(b)
        local sizes=addon.FontAPI.Scale(settings.Read("textSize"))
        local theme=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),nil,addon.DialogueThemes.Fixed(settings.Get()))
        local g,ts=spec.measure(c,b,sizes,theme)
        return g,ts,theme
    end
    local function corners()
        if addon.CornersUI and addon.CornersUI.Schedule then addon.CornersUI.Schedule() end
    end
    local function place()
        local b,joined=block()
        local g,ts,theme=measure(b)
        local before=c.geometry
        c.geometry=g
        spec.layout(c,g,ts,theme,joined)
        addon.UnitView.TextSettings(c.view,settings,code)
        if joined then c.root:SetFrameLevel(addon.ActionBarsUI.Surface().root:GetFrameLevel()+2) end
        c.view.art:SetFrameLevel(c.root:GetFrameLevel()+1); c.view.front:SetFrameLevel(c.root:GetFrameLevel()+2)
        blockKey=keyOf(b,joined)
        if not before or before.left~=g.left or before.top~=g.top or before.width~=g.width then corners() end
    end
    -- Chamado por ActionBars: a janela pertence ao contorno do bloco enquanto estiver ligada.
    function UI.Place(b)
        if not ready or not c.root then return nil end
        local ok,g=addon.DiagnosticAPI.Try(measure,b)
        return ok and g or nil
    end

    local function disable()
        local was=ready
        ready,pending,c.fixture=false,false,nil
        if spec.aux then spec.aux(c,false) end
        listener:UnregisterAllEvents()
        if not entered then listener:RegisterEvent("PLAYER_ENTERING_WORLD") end
        addon.FontAPI.Watch(nil,code.."_frame")
        if c.root then
            UnregisterStateDriver(c.root,"visibility")
            c.root:Hide()
            c.root:SetFrameStrata("LOW")
        end
        c.geometry=nil
        if was then
            if addon.CenterFade then addon.CenterFade.Refresh() end
            addon.ActionBarsUI.Layout()
            corners()
        end
    end
    local function mode()
        return spec.mode and settings.Read(option) and spec.mode(settings) or false
    end
    local function mismatch()
        return spec.mode and native().Active() and native().Full()~=mode()
    end
    local function apply()
        if testing and not visible then
            if ready then disable() end
            return
        end
        if not testing and not settings.Read(option) and native().Active() then
            if choice then settings.AfterProfile(addon.Wow.RequestUnitReload) end
        end
        if not testing and not settings.Read(option) and not native().Active() then disable(); return end
        if mismatch() and not testing and settings.Read(option) then
            if choice and not modeNotice then settings.AfterProfile(addon.Wow.RequestUnitReload); modeNotice=true end
        else modeNotice=nil end
        if failed then pending=false; return end
        if not ready then
            for _,list in ipairs({base,spec.events}) do for _,name in ipairs(list) do listener:RegisterEvent(name) end end
            for _,group in ipairs(spec.unitEvents) do
                for _,name in ipairs(group.events) do listener:RegisterUnitEvent(name,unpack(group.units)) end
            end
            if not entered then return end
            if not c.root then build() end
        end
        if restoreLayer then c.root:SetFrameStrata("LOW"); restoreLayer=nil end
        place()
        local first=not ready
        if first then RegisterStateDriver(c.root,"visibility","[petbattle] hide; show") end
        local full=spec.mode and (native().Active() and native().Full() or not native().Active() and mode())
        if full and spec.prepare then spec.prepare(c) end
        if first and not native().Active() then native().Disable(full) end
        if spec.aux then spec.aux(c,native().Full()) end
        ready,pending=true,false
        refresh()
        if first then
            addon.ActionBarsUI.Layout()
            if addon.CenterFade and not addon.ActionBarsUI.Surface() then addon.CenterFade.Refresh() end
        end
    end
    local function activationFailed(stage,fault)
        if failed then return end
        failed,pending=true,false
        addon.DiagnosticAPI.Record("interface",code.."_frame_failed",fault,{stage=stage})
        if native().Active() then
            ready=true
        else
            addon.DiagnosticAPI.Try(disable)
        end
        addon.Wow.Print("Falha ao ajustar a "..spec.title..". Consulte o diagnóstico do NerdWow.")
    end
    function UI.Layout(notify)
        if not settings or not (notify or ready or pending) then return end
        if waitingForProfile and not ready then
            pending=true
            return
        end
        if failed and not native().Active() then return end
        if notify and not testing then choice=true end
        if InCombatLockdown() or simulatedCombat then
            pending=true
            listener:RegisterEvent("PLAYER_REGEN_ENABLED")
            if notify and not simulatedCombat then addon.Wow.Print("A "..spec.title.." será ajustada ao sair do combate.") end
            return
        end
        local ok,fault=addon.DiagnosticAPI.Try(apply)
        choice=false
        if ok then return end
        if fault.message=="font_pending" then
            pending=true
            addon.FontAPI.Watch(function() addon.FontAPI.Watch(nil,code.."_frame"); UI.Layout() end,code.."_frame")
            return
        end
        activationFailed("layout",fault)
    end
    function UI.ReloadNeeded()
        return native().Active() and not settings.Read(option) or mismatch()
    end
    -- O autoteste só alterna o desenho das janelas já ativas nesta sessão.
    function UI.TestVisible(value)
        if not settings or not native().Active() or failed then return end
        testing,visible=value~=nil,value
        UI.Layout(true)
    end
    -- O bloco mudou de lugar ou de tamanho, ou as barras foram ligadas ou desligadas.
    function UI.Follow()
        if not ready or failed then return end
        local b,joined=block()
        if blockKey~=keyOf(b,joined) then UI.Layout() end
    end

    local function event(_,name,...)
        if name=="PLAYER_ENTERING_WORLD" then entered=true end
        if (name=="PLAYER_REGEN_ENABLED" or name=="PLAYER_ENTERING_WORLD" and ready) and not failed and not InCombatLockdown() then
            local ok,fault=addon.DiagnosticAPI.Try(native().Resume)
            if not ok then
                activationFailed("resume",fault)
                return
            end
        end
        if name=="PLAYER_ENTERING_WORLD" or name=="EDIT_MODE_LAYOUTS_UPDATED" or name=="PLAYER_REGEN_ENABLED" and pending then
            pending=true
            UI.Layout()
            return
        elseif name=="PLAYER_REGEN_ENABLED" then return
        elseif name=="DISPLAY_SIZE_CHANGED" or name=="UI_SCALE_CHANGED" or name=="ZONE_CHANGED_NEW_AREA" then UI.Layout(); return end
        if not ready or c.fixture then return end
        if not spec.event(c,name,...) then refresh() end
    end
    function UI.Initialize(handle)
        for _,name in ipairs({"UnitHealthPercent","CreateAbbreviateConfig","C_CurveUtil","RegisterStateDriver",spec.replaces}) do
            if not rawget(_G,name) then return end
        end
        settings=handle
        listener=CreateFrame("Frame")
        listener:SetScript("OnEvent",addon.Performance.Wrap(spec.label..".OnEvent",event))
        listener:RegisterEvent("PLAYER_ENTERING_WORLD")
        handle.Subscribe(function(keys)
            if ready and addon.UnitView.TextSettings(c.view,settings,code) then
                if c.fixture then c.Guard("sample",spec.sample) else spec.barText(c) end
            end
            for _,key in ipairs(keys) do
                if key==option or spec.modeOption and key==spec.modeOption or (observed[key] or key:match("^actionRow")) and ready then
                    UI.Layout(key==option or key==spec.modeOption); return
                end
            end
        end)
    end

    function UI.Surface()
        return ready and {root=c.root,view=c.view,geometry=c.geometry,pending=pending,unit=c.unit,fixture=c.fixture,extras=c.extras} or nil
    end
    -- Área ocupada, em unidades do UIParent com origem no alto à esquerda.
    -- reach: o que o desenho avança além do couro (moldura de classificação do alvo).
    function UI.Bounds()
        local g=ready and c.geometry or nil
        local reach=g and g.reach
        if not reach then return g end
        return {left=g.left,top=g.top-reach.top,width=g.width+reach.right,height=g.height+reach.top}
    end
    function UI.UseFixture(value)
        if not ready then return end
        if InCombatLockdown() then
            if not value then c.fixture,restoreLayer,pending=nil,true,true; refresh() end
            return
        end
        c.fixture=value
        c.root:SetFrameStrata(value and "DIALOG" or "LOW")
        UI.Layout()
        addon.ActionBarsUI.Layout()
    end
    function UI.TestExtras(sample)
        if not ready or not spec.preview or InCombatLockdown() then return end
        return spec.preview(c,sample)
    end
    -- Campos lidos pelo código seguro do cliente (120107).
    function UI.SecureFields()
        if not ready then return false,"janela inativa" end
        for _,entry in ipairs(spec.secure(c.root)) do
            for _,field in ipairs(entry[2]) do
                if not issecurevariable(entry[1],field) then return false,(entry[1]:GetName() or "quadro").."."..field end
            end
        end
        return true
    end
    function UI.Off()
        if ready or pending or native().Active() or c.root and c.root:IsVisible() then return false end
        return true
    end
    function UI.TestCombat(value) simulatedCombat=value end
    return UI,c
end
F.BUTTON={"unit","menu","type","bar","GetAttribute","GetParent","GetID"}

function F.Follow() for _,ui in ipairs(F.list) do ui.Follow() end end
function F.Layout() for _,ui in ipairs(F.list) do ui.Layout() end end
